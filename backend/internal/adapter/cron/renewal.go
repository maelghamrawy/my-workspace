package cronadapter

import (
	"context"
	"log"

	"github.com/robfig/cron/v3"

	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

// Scheduler wraps robfig/cron for daily staple renewals.
type Scheduler struct {
	c       *cron.Cron
	renewal *usecase.RenewalUsecase
}

func NewScheduler(renewal *usecase.RenewalUsecase) *Scheduler {
	return &Scheduler{
		c:       cron.New(),
		renewal: renewal,
	}
}

// Start registers a daily job (00:05 UTC) and starts the cron runner.
func (s *Scheduler) Start() error {
	_, err := s.c.AddFunc("5 0 * * *", func() {
		ctx := context.Background()
		results, err := s.renewal.RunDaily(ctx)
		if err != nil {
			log.Printf("cron renewal: %v", err)
			return
		}
		log.Printf("cron renewal: renewed %d workspace(s)", len(results))
	})
	if err != nil {
		return err
	}
	s.c.Start()
	return nil
}

func (s *Scheduler) Stop() context.Context {
	return s.c.Stop()
}

// RunOnce executes the renewal job immediately (tests / manual trigger).
func (s *Scheduler) RunOnce(ctx context.Context) ([]usecase.RenewalResult, error) {
	return s.renewal.RunDaily(ctx)
}
