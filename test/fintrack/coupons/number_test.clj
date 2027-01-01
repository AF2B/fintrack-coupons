(ns fintrack.coupons.number-test
  (:require
   [clojure.string :as str]
   [clojure.test :refer [are deftest]]
   [clojure.test.check.clojure-test :as check]
   [clojure.test.check.generators :as gen]
   [clojure.test.check.properties :as prop]
   [fintrack.coupons.number :as number]))

(def ^:private tries 200)

(deftest what-is-beyond-the-cent-is-rounded
  (are [written amount] (= amount (number/cents written))
    "0"     0
    "12"    1200
    "12.3"  1230
    "5.894" 589
    "5.895" 590
    "0.999" 100
    ""      nil
    "."     nil
    "1,5"   nil
    "-1"    nil
    "1e3"   nil
    "1.2.3" nil
    "99999999999999999999" nil))

(deftest a-page-writes-the-numbers-in-another-way
  (are [written plain] (= plain (number/from-page written))
    "2"            "2"
    "0,558"        "0.558"
    "1.0000"       "1.0000"
    "2.5"          "2.5"
    "1.234"        "1234"
    "1.234,5"      "1234.5"
    "1.234.567,89" "1234567.89"
    "1234,5"       "1234.5"))

(defn- grouped
  "Writes a whole number with a point between its thousands."
  [whole]
  (->> (str/reverse (str whole))
       (partition-all 3)
       (map str/join)
       (str/join ".")
       str/reverse))

(check/defspec an-amount-is-read-back-from-a-page-and-from-a-document tries
  (prop/for-all [whole    (gen/large-integer* {:min 0 :max 99999999})
                 decimals (gen/choose 0 99)]
    (let [written  (format "%02d" decimals)
          expected (+ (* 100 whole) decimals)]
      (= expected
         (number/cents (str whole "." written))
         (number/cents (number/from-page (str (grouped whole) ","
                                              written)))))))
