package coupon

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestFragmentsStopAfterTheLargestCoupon(t *testing.T) {
	page := strings.Repeat(`<b class="valor">1</b>`, 2*maxFragments)

	require.Len(t, fragments(page, isPart), maxFragments)
}

// The reader of tags finds the same ones as the pattern, which is slower.
func FuzzNextTagIsTheOneOfThePattern(f *testing.F) {
	for _, page := range []string{
		"", "<", "<a", "<a>", `<b class="x">1 < 2</b>`, "< a><1><!-- x --></td ><a<b>", "<a href='>'>",
	} {
		f.Add(page)
	}
	f.Fuzz(func(t *testing.T, page string) {
		places := make([][]int, 0, len(page))
		for next, isTag := nextTag(page, 0); isTag; next, isTag = nextTag(page, next.end) {
			places = append(places, []int{next.start, next.end})
		}

		want := tagPattern.FindAllStringIndex(page, -1)

		require.Len(t, places, len(want))
		for index := range want {
			require.Equal(t, want[index], places[index])
		}
	})
}

func BenchmarkNextTag(b *testing.B) {
	const page = `<td class="RCod" id="x">123</td>`
	b.ReportAllocs()
	for b.Loop() {
		if _, isTag := nextTag(page, 0); !isTag {
			b.Fatal("no tag")
		}
	}
}

func BenchmarkTagPattern(b *testing.B) {
	const page = `<td class="RCod" id="x">123</td>`
	b.ReportAllocs()
	for b.Loop() {
		if tagPattern.FindStringIndex(page) == nil {
			b.Fatal("no tag")
		}
	}
}
