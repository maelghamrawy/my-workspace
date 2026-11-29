package usecase

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type StapleUsecase struct {
	staples    *repository.StapleRepository
	workspaces *repository.WorkspaceRepository
	bus        RealtimePublisher
	now        func() time.Time
}

func NewStapleUsecase(staples *repository.StapleRepository, workspaces *repository.WorkspaceRepository, bus RealtimePublisher) *StapleUsecase {
	if bus == nil {
		bus = noopPublisher{}
	}
	return &StapleUsecase{staples: staples, workspaces: workspaces, bus: bus, now: time.Now}
}

func (u *StapleUsecase) requireRecurringMember(ctx context.Context, workspaceID, userID uuid.UUID) (domain.Workspace, error) {
	ok, err := u.workspaces.IsMember(ctx, workspaceID, userID)
	if err != nil {
		return domain.Workspace{}, err
	}
	if !ok {
		return domain.Workspace{}, domain.Wrap(domain.ErrForbidden, "forbidden", "not a workspace member")
	}
	ws, err := u.workspaces.GetByID(ctx, workspaceID, u.now().UTC())
	if err != nil {
		return domain.Workspace{}, err
	}
	if err := domain.RequireRecurringWorkspace(ws.Type); err != nil {
		return domain.Workspace{}, err
	}
	return ws, nil
}

func (u *StapleUsecase) List(ctx context.Context, userID, workspaceID uuid.UUID) ([]domain.Staple, error) {
	if _, err := u.requireRecurringMember(ctx, workspaceID, userID); err != nil {
		return nil, err
	}
	return u.staples.ListByWorkspace(ctx, workspaceID)
}

type CreateStapleInput struct {
	Name       string
	DefaultQty string
	Notes      *string
}

func (u *StapleUsecase) Create(ctx context.Context, userID, workspaceID uuid.UUID, in CreateStapleInput) (domain.Staple, error) {
	if _, err := u.requireRecurringMember(ctx, workspaceID, userID); err != nil {
		return domain.Staple{}, err
	}
	name := strings.TrimSpace(in.Name)
	if err := domain.ValidateStapleName(name); err != nil {
		return domain.Staple{}, err
	}
	qty := in.DefaultQty
	if qty == "" {
		qty = "1.000"
	}
	if err := domain.ValidateDefaultQty(qty); err != nil {
		return domain.Staple{}, err
	}
	qty = domain.FormatQuantity(mustQty(qty))
	var notes *string
	if in.Notes != nil {
		n := strings.TrimSpace(*in.Notes)
		if n == "" {
			notes = nil
		} else {
			notes = &n
		}
	}
	s, err := u.staples.Create(ctx, workspaceID, userID, name, qty, notes)
	if err != nil {
		return domain.Staple{}, err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "staple.created", WorkspaceID: workspaceID, OccurredAt: u.now().UTC(), Payload: s,
	})
	return s, nil
}

type UpdateStapleInput struct {
	Name       *string
	DefaultQty *string
	Notes      *string
}

func (u *StapleUsecase) Update(ctx context.Context, userID, workspaceID, stapleID uuid.UUID, in UpdateStapleInput) (domain.Staple, error) {
	if _, err := u.requireRecurringMember(ctx, workspaceID, userID); err != nil {
		return domain.Staple{}, err
	}
	existing, err := u.staples.GetByID(ctx, workspaceID, stapleID)
	if err != nil {
		return domain.Staple{}, err
	}
	name := existing.Name
	if in.Name != nil {
		name = strings.TrimSpace(*in.Name)
		if err := domain.ValidateStapleName(name); err != nil {
			return domain.Staple{}, err
		}
	}
	qty := existing.DefaultQty
	if in.DefaultQty != nil {
		qty = *in.DefaultQty
		if err := domain.ValidateDefaultQty(qty); err != nil {
			return domain.Staple{}, err
		}
		qty = domain.FormatQuantity(mustQty(qty))
	}
	notes := existing.Notes
	if in.Notes != nil {
		n := strings.TrimSpace(*in.Notes)
		if n == "" {
			notes = nil
		} else {
			notes = &n
		}
	}
	s, err := u.staples.Update(ctx, workspaceID, stapleID, name, qty, notes)
	if err != nil {
		return domain.Staple{}, err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "staple.updated", WorkspaceID: workspaceID, OccurredAt: u.now().UTC(), Payload: s,
	})
	return s, nil
}

func (u *StapleUsecase) Delete(ctx context.Context, userID, workspaceID, stapleID uuid.UUID) error {
	if _, err := u.requireRecurringMember(ctx, workspaceID, userID); err != nil {
		return err
	}
	if err := u.staples.Delete(ctx, workspaceID, stapleID); err != nil {
		return err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "staple.deleted", WorkspaceID: workspaceID, OccurredAt: u.now().UTC(),
		Payload: map[string]string{"staple_id": stapleID.String()},
	})
	return nil
}

func mustQty(s string) float64 {
	v, _ := domain.ParseQuantity(s)
	return v
}
