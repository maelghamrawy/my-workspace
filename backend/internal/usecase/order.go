package usecase

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type OrderUsecase struct {
	orders     *repository.OrderRepository
	workspaces *repository.WorkspaceRepository
	bus        RealtimePublisher
	notify     *NotifyUsecase
	now        func() time.Time
}

func NewOrderUsecase(orders *repository.OrderRepository, workspaces *repository.WorkspaceRepository, bus RealtimePublisher) *OrderUsecase {
	if bus == nil {
		bus = noopPublisher{}
	}
	return &OrderUsecase{orders: orders, workspaces: workspaces, bus: bus, now: time.Now}
}

// WithNotify attaches push notifications for new pending orders.
func (u *OrderUsecase) WithNotify(n *NotifyUsecase) *OrderUsecase {
	u.notify = n
	return u
}

func (u *OrderUsecase) requireMember(ctx context.Context, workspaceID, userID uuid.UUID) error {
	ok, err := u.workspaces.IsMember(ctx, workspaceID, userID)
	if err != nil {
		return err
	}
	if !ok {
		return domain.Wrap(domain.ErrForbidden, "forbidden", "not a workspace member")
	}
	return nil
}

func (u *OrderUsecase) List(ctx context.Context, userID, workspaceID uuid.UUID, billingCycle, status string) ([]domain.Order, string, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return nil, "", err
	}
	cycle := billingCycle
	if cycle == "" {
		cycle = domain.CurrentBillingCycle(u.now().UTC())
	}
	if err := domain.ValidateBillingCycle(cycle); err != nil {
		return nil, "", err
	}
	var statusPtr *domain.OrderStatus
	if status != "" {
		switch domain.OrderStatus(status) {
		case domain.OrderPending, domain.OrderPurchased:
			s := domain.OrderStatus(status)
			statusPtr = &s
		default:
			return nil, "", domain.Wrap(domain.ErrValidation, "validation_failed", "status must be pending or purchased")
		}
	}
	items, err := u.orders.ListByWorkspace(ctx, workspaceID, cycle, statusPtr)
	return items, cycle, err
}

func (u *OrderUsecase) ListPending(ctx context.Context, userID uuid.UUID, billingCycle string) ([]domain.Order, error) {
	cycle := billingCycle
	if cycle == "" {
		cycle = domain.CurrentBillingCycle(u.now().UTC())
	}
	if err := domain.ValidateBillingCycle(cycle); err != nil {
		return nil, err
	}
	return u.orders.ListPendingForUser(ctx, userID, cycle)
}

type CreateOrderInput struct {
	Name         string
	BillingCycle string
}

func (u *OrderUsecase) Create(ctx context.Context, userID, workspaceID uuid.UUID, in CreateOrderInput) (domain.Order, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return domain.Order{}, err
	}
	name := strings.TrimSpace(in.Name)
	if err := domain.ValidateOrderName(name); err != nil {
		return domain.Order{}, err
	}
	cycle := in.BillingCycle
	if cycle == "" {
		cycle = domain.CurrentBillingCycle(u.now().UTC())
	}
	if err := domain.ValidateBillingCycle(cycle); err != nil {
		return domain.Order{}, err
	}
	o, err := u.orders.Create(ctx, workspaceID, userID, name, cycle, nil)
	if err != nil {
		return domain.Order{}, err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "order.created", WorkspaceID: workspaceID, BillingCycle: cycle, OccurredAt: u.now().UTC(), Payload: o,
	})
	if u.notify != nil {
		u.notify.NotifyPendingOrder(ctx, userID, o)
	}
	return o, nil
}

func (u *OrderUsecase) Update(ctx context.Context, userID, workspaceID, orderID uuid.UUID, name string) (domain.Order, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return domain.Order{}, err
	}
	n := strings.TrimSpace(name)
	if err := domain.ValidateOrderName(n); err != nil {
		return domain.Order{}, err
	}
	o, err := u.orders.UpdateName(ctx, workspaceID, orderID, n)
	if err != nil {
		return domain.Order{}, err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "order.updated", WorkspaceID: workspaceID, BillingCycle: o.BillingCycle, OccurredAt: u.now().UTC(), Payload: o,
	})
	return o, nil
}

func (u *OrderUsecase) Delete(ctx context.Context, userID, workspaceID, orderID uuid.UUID) error {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return err
	}
	if err := u.orders.DeletePending(ctx, workspaceID, orderID); err != nil {
		return err
	}
	u.bus.Publish(RealtimeEvent{
		Event: "order.deleted", WorkspaceID: workspaceID, OccurredAt: u.now().UTC(),
		Payload: map[string]string{"order_id": orderID.String()},
	})
	return nil
}

type PurchaseInput struct {
	Quantity string
	Price    string
}

type PurchaseOutput struct {
	Order     domain.Order
	Workspace domain.Workspace
}

func (u *OrderUsecase) Purchase(ctx context.Context, userID, workspaceID, orderID uuid.UUID, in PurchaseInput) (PurchaseOutput, error) {
	if err := u.requireMember(ctx, workspaceID, userID); err != nil {
		return PurchaseOutput{}, err
	}
	if err := domain.ValidatePurchaseAmounts(in.Quantity, in.Price); err != nil {
		return PurchaseOutput{}, err
	}
	qty := domain.FormatQuantity(mustQty(in.Quantity))
	price := domain.FormatMoney(mustMoney(in.Price))
	res, err := u.orders.Purchase(ctx, workspaceID, orderID, userID, qty, price, u.now().UTC())
	if err != nil {
		return PurchaseOutput{}, err
	}
	spent := domain.FormatMoney(mustMoney(res.Workspace.SpentAmount))
	u.bus.Publish(RealtimeEvent{
		Event: "order.purchased", WorkspaceID: workspaceID, BillingCycle: res.Order.BillingCycle, OccurredAt: u.now().UTC(),
		Payload: map[string]any{
			"order":            res.Order,
			"spent_amount":     spent,
			"remaining_budget": domain.RemainingBudget(res.Workspace.BudgetAmount, spent),
		},
	})
	return PurchaseOutput{Order: res.Order, Workspace: res.Workspace}, nil
}

func mustMoney(s string) float64 {
	v, _ := domain.ParseMoney(s)
	return v
}
