package usecase

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type NotifyUsecase struct {
	workspaces *repository.WorkspaceRepository
	notifier   PushNotifier
}

func NewNotifyUsecase(workspaces *repository.WorkspaceRepository, notifier PushNotifier) *NotifyUsecase {
	if notifier == nil {
		notifier = NoopNotifier{}
	}
	return &NotifyUsecase{workspaces: workspaces, notifier: notifier}
}

// NotifyShopping alerts other members using the workspace's custom alert_label.
func (u *NotifyUsecase) NotifyShopping(ctx context.Context, actorID, workspaceID uuid.UUID) error {
	ok, err := u.workspaces.IsMember(ctx, workspaceID, actorID)
	if err != nil {
		return err
	}
	if !ok {
		return domain.Wrap(domain.ErrForbidden, "forbidden", "not a workspace member")
	}
	ws, err := u.workspaces.GetByID(ctx, workspaceID, time.Now().UTC())
	if err != nil {
		return err
	}
	alertLabel := ""
	if ws.AlertLabel != nil {
		alertLabel = strings.TrimSpace(*ws.AlertLabel)
	}
	if alertLabel == "" {
		return domain.Wrap(domain.ErrValidation, "validation_failed", "workspace has no alert_label")
	}
	actor, err := u.workspaces.ListMembers(ctx, workspaceID)
	if err != nil {
		return err
	}
	actorName := "A member"
	for _, m := range actor {
		if m.UserID == actorID {
			actorName = m.DisplayName
			break
		}
	}
	exclude := actorID
	tokens, err := u.workspaces.ListMemberFCMTokens(ctx, workspaceID, &exclude)
	if err != nil {
		return err
	}
	if len(tokens) == 0 {
		return nil
	}
	return u.notifier.Notify(ctx, tokens,
		ws.Name,
		actorName+": "+alertLabel,
		map[string]string{
			"type":         "notify.shopping",
			"workspace_id": workspaceID.String(),
		},
	)
}

// NotifyPendingOrder alerts other members about a newly created pending order.
func (u *NotifyUsecase) NotifyPendingOrder(ctx context.Context, actorID uuid.UUID, order domain.Order) {
	exclude := actorID
	tokens, err := u.workspaces.ListMemberFCMTokens(ctx, order.WorkspaceID, &exclude)
	if err != nil || len(tokens) == 0 {
		return
	}
	name := strings.TrimSpace(order.Name)
	wsName := strings.TrimSpace(order.WorkspaceName)
	_ = u.notifier.Notify(ctx, tokens,
		"New pending order",
		name+" added to "+wsName,
		map[string]string{
			"type":          "order.created",
			"workspace_id":  order.WorkspaceID.String(),
			"order_id":      order.ID.String(),
			"billing_cycle": order.BillingCycle,
		},
	)
}
