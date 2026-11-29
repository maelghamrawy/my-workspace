package domain

import (
	"testing"
	"time"
)

func TestMatchesRenewalDay(t *testing.T) {
	loc := time.UTC
	cases := []struct {
		name       string
		renewalDay int16
		day        time.Time
		want       bool
	}{
		{"exact day", 15, time.Date(2026, 3, 15, 12, 0, 0, 0, loc), true},
		{"wrong day", 15, time.Date(2026, 3, 14, 12, 0, 0, 0, loc), false},
		{"day 31 on 31-day month", 31, time.Date(2026, 1, 31, 0, 0, 0, 0, loc), true},
		{"day 31 on 30-day month last day", 31, time.Date(2026, 4, 30, 0, 0, 0, 0, loc), true},
		{"day 31 on 30-day month not last", 31, time.Date(2026, 4, 29, 0, 0, 0, 0, loc), false},
		{"day 31 on Feb non-leap", 31, time.Date(2026, 2, 28, 0, 0, 0, 0, loc), true},
		{"day 29 on Feb non-leap", 29, time.Date(2026, 2, 28, 0, 0, 0, 0, loc), true},
		{"day 29 on leap Feb", 29, time.Date(2024, 2, 29, 0, 0, 0, 0, loc), true},
		{"day 30 on leap Feb last day", 30, time.Date(2024, 2, 29, 0, 0, 0, 0, loc), true},
		{"invalid day", 0, time.Date(2026, 1, 1, 0, 0, 0, 0, loc), false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := MatchesRenewalDay(tc.renewalDay, tc.day)
			if got != tc.want {
				t.Fatalf("MatchesRenewalDay(%d, %s)=%v want %v", tc.renewalDay, tc.day.Format("2006-01-02"), got, tc.want)
			}
		})
	}
}
