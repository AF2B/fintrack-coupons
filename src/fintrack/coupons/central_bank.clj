(ns fintrack.coupons.central-bank
  "The official inflation, which the central bank publishes. The visit carries
   nothing about who asks: it is the same one for everybody.

   A series is a vector with the change of each :month, from the oldest to the
   newest, as :change-bp, in basis points."
  (:require
   [borba.railway :as railway]
   [fintrack.calendar :as calendar]
   [fintrack.coupons.government :as government]
   [fintrack.decimal :as decimal]
   [fintrack.service.json :as json]
   [integrant.core :as ig])
  (:import
   (java.math RoundingMode)
   (java.net URI)))

(set! *warn-on-reflection* true)

(def ^:private points-per-percent 100M)

(def ^:private published-months
  "Prices are compared for a year, and the index of a month comes out in the
   next one."
  15)

(def ^:private series-address
  "Series 433 is the IPCA: the change of each month, in percent."
  (URI. (str "https://api.bcb.gov.br/dados/serie/bcdata.sgs.433/dados/ultimos/"
             published-months
             "?formato=json")))

(def ^:private fresh-seconds (* 6 60 60))

(def ^:private retry-seconds
  "Who asks in the meantime does not wait for a site that is down."
  60)

;; Reading

(defn- first-day->month
  "Reads a month from its first day, such as 01/11/2026, or returns nil."
  [written]
  (when-let [[_ month year] (re-matches #"01/([0-9]{2})/([0-9]{4})" written)]
    (calendar/parse-month (str year "-" month))))

(defn- percent->points
  "Reads a percentage, such as -0.32, in basis points, or returns nil."
  [written]
  (when-let [percent (decimal/parse written)]
    (let [points (.setScale ^BigDecimal (* percent points-per-percent)
                            0
                            RoundingMode/HALF_UP)]
      (when (< (.precision points) 10)
        (.longValueExact points)))))

(defn- monthly-change
  "Returns a month of the series, or nil when it cannot be read."
  [published]
  (let [{:keys [data valor]} (when (map? published) published)]
    (when (and (string? data) (string? valor))
      (let [month  (first-day->month data)
            change (percent->points valor)]
        (when (and month change)
          {:month month :change-bp change})))))

(defn parse-series
  "Reads the series as the central bank writes it, or returns the failure.
   - content: its JSON, as bytes"
  [content]
  (let [published (json/parse content)
        series    (when (sequential? published)
                    (mapv monthly-change published))]
    (if (and (seq series) (every? some? series))
      (railway/right series)
      (railway/failure :unavailable {:cause "the series cannot be read"}))))

;; Remembering

(defn- visit
  [open-page]
  (let [page (open-page series-address)]
    (if (railway/left? page)
      page
      (parse-series (railway/unwrap page)))))

(defn- renewed
  "Returns what is known after a visit: the :answer, and until when it is
   enough. While the central bank does not answer, the last known series is
   still the right one for its months."
  [known
   answer
   now]
  (if (railway/right? answer)
    {:answer answer :enough-until (+ now fresh-seconds)}
    {:answer       (if (some-> known :answer railway/right?)
                     (:answer known)
                     answer)
     :enough-until (+ now retry-seconds)}))

(defn remembering
  "Returns a function without arguments that gives the series or the failure. It
   remembers the answer, which changes once a month.
   - open-page: a function of a URI that returns its bytes or a failure
   - clock: a function without arguments that returns the seconds of a clock
     that never goes back"
  [open-page clock]
  (let [memory (atom nil)]
    (fn []
      ;; Who arrives during a visit waits for its answer.
      (locking memory
        (let [known @memory
              now   (clock)]
          (:answer
           (if (and known (< now (:enough-until known)))
             known
             (reset! memory (renewed known (visit open-page) now)))))))))

(defn- seconds
  []
  (quot (System/nanoTime) 1000000000))

(defmethod ig/init-key :fintrack.coupons/central-bank
  [_ {:keys [government]}]
  {:inflation (remembering #(government/open government %) seconds)})
