package domain

import "time"

// MatchesRenewalDay reports whether a recurring workspace with the given
// renewal_day (1–31) should renew on the calendar day of now.
//
// For renewal_day 29–31, shorter months renew on the last day of the month
// when that day does not exist (e.g. renewal_day=31 runs on Feb 28/29).
func MatchesRenewalDay(renewalDay int16, now time.Time) bool {
	if renewalDay < 1 || renewalDay > 31 {
		return false
	}
	today := now.Day()
	lastDay := daysInMonth(now)
	if int(renewalDay) == today {
		return true
	}
	return int(renewalDay) > lastDay && today == lastDay
}

func daysInMonth(t time.Time) int {
	return time.Date(t.Year(), t.Month()+1, 0, 0, 0, 0, 0, t.Location()).Day()
}

// RenewalBillingCycle is the YYYY-MM cycle that a renewal on `now` targets.
func RenewalBillingCycle(now time.Time) string {
	return CurrentBillingCycle(now)
}
