package usecase

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type WorkspaceUsecase struct {
	workspaces *repository.WorkspaceRepository
	bus        RealtimePublisher
	now        func() time.Time
}

func NewWorkspaceUsecase(workspaces *repository.WorkspaceRepository, bus RealtimePublisher) *WorkspaceUsecase {
	if bus == nil {
		bus = noopPublisher{}
	}
	return &WorkspaceUsecase{workspaces: workspaces, bus: bus, now: time.Now}
}

type CreateWorkspaceInput struct {
	Name         string
	Type         domain.WorkspaceType
	RenewalDay   *int16
	ActiveMonth  *string
	BudgetAmount string
	AlertLabel   *string
}

func (u *WorkspaceUsecase) Create(ctx context.Context, userID uuid.UUID, in CreateWorkspaceInput) (domain.Workspace, error) {
	budget := in.BudgetAmount
	if budget == "" {
		budget = "0.00"
	}
	if err := domain.ValidateWorkspaceCreate(in.Name, in.Type, in.RenewalDay, in.ActiveMonth, budget); err != nil {
		return domain.Workspace{}, err
	}
	alertLabel := in.AlertLabel
	if alertLabel != nil {
		normalized, err := domain.NormalizeAlertLabel(*alertLabel)
		if err != nil {
			return domain.Workspace{}, err
		}
		alertLabel = normalized
	}
	return u.workspaces.Create(ctx, strings.TrimSpace(in.Name), in.Type, in.RenewalDay, in.ActiveMonth, budget, alertLabel, userID)
}

func (u *WorkspaceUsecase) List(ctx context.Context, userID uuid.UUID, view string) ([]domain.Workspace, error) {
	if view == "" {
		view = "home"
	}
	if view != "home" && view != "reports" {
		return nil, domain.Wrap(domain.ErrValidation, "validation_failed", "view must be home or reports")
	}
	return u.workspaces.ListForUser(ctx, userID, view, u.now().UTC())
}

func (u *WorkspaceUsecase) Get(ctx context.Context, userID, workspaceID uuid.UUID) (domain.Workspace, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return domain.Workspace{}, err
	}
	return u.workspaces.GetByID(ctx, workspaceID, u.now().UTC())
}

type UpdateWorkspaceInput struct {
	Name          *string
	BudgetAmount  *string
	RenewalDay    *int16
	AlertLabel    *string
	SetAlertLabel bool
}

func (u *WorkspaceUsecase) Update(ctx context.Context, userID, workspaceID uuid.UUID, in UpdateWorkspaceInput) (domain.Workspace, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return domain.Workspace{}, err
	}
	if in.Name != nil {
		n := strings.TrimSpace(*in.Name)
		if len(n) < 1 || len(n) > 120 {
			return domain.Workspace{}, domain.Wrap(domain.ErrValidation, "validation_failed", "name must be 1-120 characters")
		}
		in.Name = &n
	}
	if in.BudgetAmount != nil {
		if _, err := domain.ParseMoney(*in.BudgetAmount); err != nil {
			return domain.Workspace{}, err
		}
	}
	if in.SetAlertLabel {
		normalized, err := domain.NormalizeAlertLabel("")
		if in.AlertLabel != nil {
			normalized, err = domain.NormalizeAlertLabel(*in.AlertLabel)
		}
		if err != nil {
			return domain.Workspace{}, err
		}
		in.AlertLabel = normalized
	}
	ws, err := u.workspaces.Update(ctx, workspaceID, in.Name, in.BudgetAmount, in.RenewalDay, in.AlertLabel, in.SetAlertLabel, u.now().UTC())
	if err != nil {
		return domain.Workspace{}, err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "workspace.updated", WorkspaceID: workspaceID, BillingCycle: ws.BillingCycle, OccurredAt: u.now().UTC(),
		Payload: ws,
	})
	return ws, nil
}

func (u *WorkspaceUsecase) Delete(ctx context.Context, userID, workspaceID uuid.UUID) error {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return err
	}
	return u.workspaces.Delete(ctx, workspaceID)
}

func (u *WorkspaceUsecase) Join(ctx context.Context, userID uuid.UUID, inviteCode string) (domain.Workspace, error) {
	code := strings.TrimSpace(inviteCode)
	if len(code) < 6 || len(code) > 32 {
		return domain.Workspace{}, domain.Wrap(domain.ErrValidation, "validation_failed", "invite_code is invalid")
	}
	return u.workspaces.JoinByInvite(ctx, code, userID, u.now().UTC())
}

func (u *WorkspaceUsecase) Members(ctx context.Context, userID, workspaceID uuid.UUID) ([]domain.WorkspaceMember, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return nil, err
	}
	return u.workspaces.ListMembers(ctx, workspaceID)
}

func (u *WorkspaceUsecase) requireMember(ctx context.Context, workspaceID, userID uuid.UUID) error {
	ok, err := u.workspaces.IsMember(ctx, workspaceID, userID)
	if err != nil {
		return err
	}
	if !ok {
		return domain.Wrap(domain.ErrForbidden, "forbidden", "not a workspace member")
	}
	return nil
}

func (u *WorkspaceUsecase) IsMember(ctx context.Context, workspaceID, userID uuid.UUID) (bool, error) {
	return u.workspaces.IsMember(ctx, workspaceID, userID)
}
