package usecase

import (
	"context"
	"log"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type RenewalUsecase struct {
	workspaces *repository.WorkspaceRepository
	staples    *repository.StapleRepository
	orders     *repository.OrderRepository
	bus        RealtimePublisher
	notifier   PushNotifier
	now        func() time.Time
}

func NewRenewalUsecase(
	workspaces *repository.WorkspaceRepository,
	staples *repository.StapleRepository,
	orders *repository.OrderRepository,
	bus RealtimePublisher,
	notifier PushNotifier,
) *RenewalUsecase {
	if bus == nil {
		bus = noopPublisher{}
	}
	if notifier == nil {
		notifier = NoopNotifier{}
	}
	return &RenewalUsecase{
		workspaces: workspaces,
		staples:    staples,
		orders:     orders,
		bus:        bus,
		notifier:   notifier,
		now:        time.Now,
	}
}

// WithClock overrides the clock (tests).
func (u *RenewalUsecase) WithClock(now func() time.Time) *RenewalUsecase {
	u.now = now
	return u
}

type RenewalResult struct {
	WorkspaceID     uuid.UUID
	BillingCycle    string
	CreatedOrderIDs []uuid.UUID
}

// RunDaily renews every recurring workspace whose renewal_day matches today
// (including short-month fall-through for days 29–31).
func (u *RenewalUsecase) RunDaily(ctx context.Context) ([]RenewalResult, error) {
	now := u.now().UTC()
	workspaces, err := u.workspaces.ListRecurring(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]RenewalResult, 0)
	for _, ws := range workspaces {
		if ws.RenewalDay == nil || !domain.MatchesRenewalDay(*ws.RenewalDay, now) {
			continue
		}
		res, err := u.RenewWorkspace(ctx, ws, domain.RenewalBillingCycle(now))
		if err != nil {
			log.Printf("renewal: workspace %s: %v", ws.ID, err)
			continue
		}
		if len(res.CreatedOrderIDs) > 0 {
			out = append(out, res)
		}
	}
	return out, nil
}

func (u *RenewalUsecase) RenewWorkspace(ctx context.Context, ws domain.Workspace, billingCycle string) (RenewalResult, error) {
	if err := domain.ValidateBillingCycle(billingCycle); err != nil {
		return RenewalResult{}, err
	}
	staples, err := u.staples.ListByWorkspace(ctx, ws.ID)
	if err != nil {
		return RenewalResult{}, err
	}
	createdIDs := make([]uuid.UUID, 0)
	for _, s := range staples {
		sid := s.ID
		o, inserted, err := u.orders.CreateFromStapleIdempotent(ctx, ws.ID, ws.CreatedBy, sid, s.Name, billingCycle)
		if err != nil {
			return RenewalResult{}, err
		}
		if !inserted {
			continue
		}
		createdIDs = append(createdIDs, o.ID)
	}

	idsAsStrings := make([]string, len(createdIDs))
	for i, id := range createdIDs {
		idsAsStrings[i] = id.String()
	}
	if len(createdIDs) > 0 {
		u.bus.Publish(RealtimeEvent{
			Event:        "billing_cycle.renewed",
			WorkspaceID:  ws.ID,
			BillingCycle: billingCycle,
			OccurredAt:   u.now().UTC(),
			Payload: map[string]any{
				"billing_cycle":     billingCycle,
				"created_order_ids": idsAsStrings,
			},
		})
		tokens, tokErr := u.workspaces.ListMemberFCMTokens(ctx, ws.ID, nil)
		if tokErr == nil && len(tokens) > 0 {
			_ = u.notifier.Notify(ctx, tokens,
				"Workspace renewed",
				"New pending orders were added for "+ws.Name,
				map[string]string{
					"type":          "billing_cycle.renewed",
					"workspace_id":  ws.ID.String(),
					"billing_cycle": billingCycle,
				},
			)
		}
	}
	return RenewalResult{WorkspaceID: ws.ID, BillingCycle: billingCycle, CreatedOrderIDs: createdIDs}, nil
}
