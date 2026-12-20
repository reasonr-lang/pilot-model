package main

import (
	"flag"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

func main() {
	url := flag.String("url", "http://127.0.0.1:18096", "")
	dur := flag.Duration("dur", 10*time.Second, "")
	pace := flag.Duration("pace", 0, "a pause after each action of a worker")
	flag.Parse()
	http.DefaultTransport.(*http.Transport).MaxIdleConnsPerHost = 32
	var ok, failed, retried atomic.Int64
	var billing, fleet atomic.Int64
	post := func(path, body string) error {
		for {
			req, _ := http.NewRequest("POST", *url+path, strings.NewReader(body))
			req.Header.Set("Authorization", "Test role=admin")
			req.Header.Set("Content-Type", "application/json")
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				return err
			}
			raw, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			if resp.StatusCode == 503 {
				retried.Add(1)
				time.Sleep(50 * time.Millisecond)
				continue
			}
			if resp.StatusCode != 200 || !strings.Contains(string(raw), "accepted") {
				return fmt.Errorf("%s: %d %s", path, resp.StatusCode, raw)
			}
			return nil
		}
	}
	stop := time.Now().Add(*dur)
	var wg sync.WaitGroup
	for w := 0; w < 6; w++ {
		wg.Add(1)
		go func(w int) {
			defer wg.Done()
			for i := 0; time.Now().Before(stop); i++ {
				id := fmt.Sprintf("00000000-0000-4%03d-8000-%012d", w, i)
				var err error
				if w%3 == 2 {
					err = post("/api/Fleet.ClassGroup/"+id+"/Add", fmt.Sprintf(`{"groupName":"G %d %d"}`, w, i))
					if err == nil {
						fleet.Add(1)
					}
				} else {
					err = post("/api/Billing.LedgerCategory/"+id+"/Add", fmt.Sprintf(`{"categoryName":"C %d %d","credits":true,"debits":true}`, w, i))
					if err == nil {
						billing.Add(1)
					}
				}
				time.Sleep(*pace)
				if err != nil {
					failed.Add(1)
					fmt.Println("failed:", err)
				} else {
					ok.Add(1)
				}
			}
		}(w)
	}
	wg.Wait()
	fmt.Printf("ok %d failed %d retried %d billing %d fleet %d\n", ok.Load(), failed.Load(), retried.Load(), billing.Load(), fleet.Load())
}
