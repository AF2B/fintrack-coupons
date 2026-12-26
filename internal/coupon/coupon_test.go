package coupon_test

import (
	"fmt"
	"os"
	"runtime"
	"runtime/debug"
	"strings"
	"testing"
	"time"
	"unicode"

	"github.com/stretchr/testify/require"

	"github.com/AF2B/fintrack-domain/calendar"

	"github.com/AF2B/fintrack-coupons/internal/coupon"
)

// keyBody is a synthetic key without its check digit.
const keyBody = "3526040000000000019165001000000042100000001"

func TestReadFindsThePurchase(t *testing.T) {
	date, err := calendar.ParseDate("2026-04-15")
	require.NoError(t, err)
	coffee := coupon.Item{
		Description: "CAFE TORRADO 500G", Code: "0123", Quantity: 20000, Unit: "UN", UnitPrice: 1890, Total: 3780,
	}
	banana := coupon.Item{
		Description: "BANANA PRATA", Code: "77", Quantity: 5580, Unit: "KG", UnitPrice: 700, Total: 390,
	}
	discounted := coffee
	discounted.Total -= 170
	key := validKey(t, keyBody)
	tests := []struct {
		name string
		file string
		want coupon.Coupon
	}{
		{"page", "page.html", coupon.Coupon{
			Key: key, Store: "MERCADO FICTÍCIO LTDA", Date: date, Total: 104000, Items: []coupon.Item{coffee, banana},
		}},
		{"document", "document.xml", coupon.Coupon{
			Key: key, Store: "MERCADO FICTÍCIO LTDA", Date: date, Total: 4000, Items: []coupon.Item{discounted, banana},
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			content := sample(t, test.file)

			found, err := coupon.Read([]byte(content), "")
			require.NoError(t, err)
			require.Equal(t, &test.want, found)

			found, err = coupon.Read(toLatin1(content), "")
			require.NoError(t, err)
			require.Equal(t, "MERCADO FICTÍCIO LTDA", found.Store, "in Latin-1")
		})
	}
}

func TestReadUsesTheKeyOfTheLinkWhenThePageHasNone(t *testing.T) {
	key := validKey(t, keyBody)
	page := strings.ReplaceAll(sample(t, "page.html"), key.String(), "")

	_, err := coupon.Read([]byte(page), "")
	require.ErrorIs(t, err, coupon.ErrUnreadable)

	found, err := coupon.Read([]byte(page), key)
	require.NoError(t, err)
	require.Equal(t, key, found.Key)
}

func TestReadFindsAKeyRightAfterAnotherNumber(t *testing.T) {
	key := validKey(t, keyBody).String()
	page := strings.Replace(sample(t, "page.html"), key, "10042 2026 "+key, 1)

	found, err := coupon.Read([]byte(page), "")

	require.NoError(t, err)
	require.Equal(t, key, found.Key.String())
}

func TestReadDropsControlCharacters(t *testing.T) {
	for _, control := range []string{"\x00", "\x07", "\x7f", "\u0085"} {
		page := strings.ReplaceAll(sample(t, "page.html"), "BANANA PRATA", control+"BANANA"+control+"PRATA")

		found, err := coupon.Read([]byte(page), "")

		require.NoError(t, err)
		require.Equal(t, "BANANA PRATA", found.Items[1].Description)
	}
}

func TestReadPrefersTheKeyOfTheLink(t *testing.T) {
	const manualKey = "52060433009911002506550120000007800267301615"
	key := validKey(t, keyBody)

	found, err := coupon.Read([]byte(strings.ReplaceAll(sample(t, "page.html"), key.String(), manualKey)), key)

	require.NoError(t, err)
	require.Equal(t, key, found.Key)
}

func TestReadIgnoresTheNameOfTheDocumentInAScript(t *testing.T) {
	page := strings.Replace(sample(t, "page.html"), "<script>", "<script>get('infNFe') && 1;", 1)

	_, err := coupon.Read([]byte(page), "")

	require.NoError(t, err)
}

// Elements inside each other never keep the same long text many times.
func TestReadDropsALongElement(t *testing.T) {
	const nested, long = 60, 1 << 20
	page := strings.Repeat(`<b class="valor">`, nested) + strings.Repeat("a", long) + strings.Repeat("</b>", nested)
	runtime.GC()
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)

	_, err := coupon.Read([]byte(page), "")

	runtime.ReadMemStats(&after)
	require.ErrorIs(t, err, coupon.ErrUnreadable)
	require.Less(t, after.TotalAlloc-before.TotalAlloc, uint64(nested*long/2))
}

// A page that is only tags never takes much more memory than itself.
func TestReadIsBoundedByTheSizeOfThePage(t *testing.T) {
	const pageBytes = 1 << 18
	const maxHeapBytes = 20 * pageBytes
	page := []byte(strings.Repeat("<a>", pageBytes/len("<a>")))

	require.Less(t, highestHeap(func() {
		_, err := coupon.Read(page, "")
		require.ErrorIs(t, err, coupon.ErrUnreadable)
	}), uint64(maxHeapBytes))
}

// highestHeap returns how much memory was in use at once, garbage aside.
func highestHeap(run func()) uint64 {
	defer debug.SetGCPercent(debug.SetGCPercent(10)) // little garbage waits
	runtime.GC()
	var before, now runtime.MemStats
	runtime.ReadMemStats(&before)
	done, highest := make(chan struct{}), before.HeapInuse
	go func() {
		defer close(done)
		run()
	}()
	samples := time.NewTicker(time.Millisecond)
	defer samples.Stop()
	for {
		select {
		case <-done:
			return highest - before.HeapInuse
		case <-samples.C:
			runtime.ReadMemStats(&now)
			highest = max(highest, now.HeapInuse)
		}
	}
}

func TestReadRefusesWhatIsNotComplete(t *testing.T) {
	page, document := sample(t, "page.html"), sample(t, "document.xml")
	tests := map[string]string{
		"nothing":              "",
		"refused by a wall":    "<html><title>Request Rejected</title>The requested URL was rejected.</html>",
		"no items":             strings.ReplaceAll(page, `"txtTit"`, `"x"`),
		"no day":               strings.ReplaceAll(page, "15/04/2026", "31/02/2026"),
		"no store":             strings.ReplaceAll(page, "txtTopo", "x"),
		"no total":             strings.ReplaceAll(page, "txtMax", "x"),
		"quantity in words":    strings.ReplaceAll(page, "0,558", "meio"),
		"too many units":       strings.ReplaceAll(page, "0,558", "100001"),
		"long description":     strings.ReplaceAll(page, "BANANA", strings.Repeat("A", 201)),
		"nothing was bought":   strings.ReplaceAll(page, "0,558", "0"),
		"price in words":       strings.ReplaceAll(page, "18,9<", "caro<"),
		"document cut":         document[:len(document)/2],
		"document, wrong key":  strings.ReplaceAll(document, "NFe35", "NFe36"),
		"document, no day":     strings.ReplaceAll(document, "2026-04-15T", "T"),
		"document, no total":   strings.ReplaceAll(document, "40.00", "x"),
		"document, wrong item": strings.ReplaceAll(document, "0.5580", "-1"),
	}
	for name, content := range tests {
		t.Run(name, func(t *testing.T) {
			_, err := coupon.Read([]byte(content), validKey(t, keyBody))
			require.ErrorIs(t, err, coupon.ErrUnreadable)
		})
	}
}

func TestReadNeverRepeatsWhoBought(t *testing.T) {
	for _, file := range []string{"page.html", "document.xml"} {
		found, err := coupon.Read([]byte(sample(t, file)), "")
		require.NoError(t, err)
		text := fmt.Sprintf("%+v", found)
		require.NotContains(t, text, "123.456.789-09")
		require.NotContains(t, text, "12345678909")
		require.NotContains(t, text, "PESSOA")
	}
}

func TestParseKey(t *testing.T) {
	accepted := map[string]string{
		"example of the manual":  "52060433009911002506550120000007800267301615",
		"in groups of four":      "5206 0433 0099 1100 2506 5501 2000 0007 8002 6730 1615",
		"letters in the company": validKey(t, "352607AB12CD34EF5612"+keyBody[20:]).String(),
	}
	for name, text := range accepted {
		t.Run(name, func(t *testing.T) {
			key, err := coupon.ParseKey(text)
			require.NoError(t, err)
			require.Equal(t, strings.ReplaceAll(text, " ", ""), key.String())
		})
	}
	refused := map[string]string{
		"nothing":             "",
		"no check digit":      keyBody,
		"wrong check digit":   "52060433009911002506550120000007800267301616",
		"another wrong digit": "52060433009911002506550120000007800267301715",
		"only letters":        strings.Repeat("A", 44),
		"not ASCII":           strings.Repeat("é", 22),
	}
	for name, text := range refused {
		t.Run(name, func(t *testing.T) {
			_, err := coupon.ParseKey(text)
			require.ErrorIs(t, err, coupon.ErrInvalidKey)
		})
	}
}

// Whatever a file has, a coupon that is read is complete, and is read the same again.
func FuzzRead(f *testing.F) {
	for _, file := range []string{"page.html", "document.xml"} {
		f.Add([]byte(sample(f, file)))
	}
	f.Fuzz(func(t *testing.T, content []byte) {
		found, err := coupon.Read(content, "")
		if err != nil {
			require.ErrorIs(t, err, coupon.ErrUnreadable)
			return
		}
		require.False(t, found.Store == "" || strings.ContainsFunc(found.Store, unicode.IsControl))
		require.Positive(t, found.Total)
		require.NotEmpty(t, found.Items)
		for _, item := range found.Items {
			require.NotEmpty(t, item.Description)
			require.False(t, strings.ContainsFunc(item.Description+item.Code+item.Unit, unicode.IsControl))
			require.Positive(t, item.Quantity)
			require.False(t, item.Total < 0 || item.UnitPrice < 0)
		}
		again, err := coupon.Read(content, "")
		require.NoError(t, err)
		require.Equal(t, found, again)
	})
}

func BenchmarkReadPage(b *testing.B) {
	page := []byte(sample(b, "page.html"))
	b.ReportAllocs()
	for b.Loop() {
		if _, err := coupon.Read(page, ""); err != nil {
			b.Fatal(err)
		}
	}
}

func sample(tb testing.TB, file string) string {
	tb.Helper()
	content, err := os.ReadFile("testdata/" + file)
	require.NoError(tb, err)
	return strings.ReplaceAll(string(content), "KEY", validKey(tb, keyBody).String())
}

// validKey completes a key with its check digit.
func validKey(tb testing.TB, body string) coupon.Key {
	tb.Helper()
	for digit := range 10 {
		if key, err := coupon.ParseKey(fmt.Sprint(body, digit)); err == nil {
			return key
		}
	}
	tb.Fatalf("no check digit for %q", body)
	return ""
}

func toLatin1(text string) []byte {
	converted := make([]byte, 0, len(text))
	for _, character := range text {
		converted = append(converted, byte(character))
	}
	return converted
}
