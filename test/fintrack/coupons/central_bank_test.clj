(ns fintrack.coupons.central-bank-test
  (:require
   [borba.railway :as railway]
   [clojure.test :refer [are deftest is]]
   [fintrack.coupons.central-bank :as central-bank]
   [fintrack.coupons.sample :as sample])
  (:import
   (java.time YearMonth)))

(set! *warn-on-reflection* true)

(def ^:private day-seconds (* 24 60 60))

(def ^:private published
  (sample/utf-8 (str "[{\"data\":\"01/08/2026\",\"valor\":\"-0.32\"},"
                     "{\"data\":\"01/09/2026\",\"valor\":\"0.82\"}]")))

(def ^:private series
  (railway/right [{:month (YearMonth/parse "2026-08") :change-bp -32}
                  {:month (YearMonth/parse "2026-09") :change-bp 82}]))

(def ^:private down
  (railway/failure :unavailable {:cause "status 502"}))

(deftest the-series-is-read-as-it-is-published
  (is (= series (central-bank/parse-series published))))

(deftest what-is-not-a-series-is-refused
  (are [content]
       (= (railway/failure :unavailable {:cause "the series cannot be read"})
          (central-bank/parse-series (sample/utf-8 content)))
    ""
    "[]"
    "{}"
    "[1]"
    "<html>"
    "[{\"data\":\"15/11/2026\",\"valor\":\"0.36\"}]"
    "[{\"data\":\"01/13/2026\",\"valor\":\"0.36\"}]"
    "[{\"data\":\"01/11/2026\",\"valor\":\"0,36\"}]"
    "[{\"data\":\"01/11/2026\",\"valor\":0.36}]"
    "[{\"data\":\"01/11/2026\"}]"))

(deftest an-answer-is-remembered-and-a-failure-does-not-erase-it
  (let [now       (atom 0)
        visits    (atom 0)
        answer    (atom (railway/right published))
        inflation (central-bank/remembering (fn [_address]
                                              (swap! visits inc)
                                              @answer)
                                            #(deref now))]
    (is (= [series series] [(inflation) (inflation)]))
    (is (= 1 @visits))
    (reset! answer down)
    (reset! now day-seconds)
    (is (= series (inflation)))
    (is (= 2 @visits))))

(deftest a-failure-is-not-asked-again-at-once
  (let [now       (atom 0)
        answer    (atom down)
        inflation (central-bank/remembering (fn [_address] @answer)
                                            #(deref now))]
    (is (= down (inflation)))
    (reset! answer (railway/right published))
    (is (= down (inflation)))
    (reset! now 61)
    (is (= series (inflation)))))
