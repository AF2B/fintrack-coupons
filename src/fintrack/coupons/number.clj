(ns fintrack.coupons.number
  "The numbers of a coupon, read exactly. What a coupon has beyond the last
   digit that is kept is rounded, half up."
  (:require
   [clojure.string :as str]
   [fintrack.decimal :as decimal])
  (:import
   (java.math RoundingMode)))

(set! *warn-on-reflection* true)

(def ^:private cents-per-real 100M)

(def ^:private parts-per-unit
  "A quantity is kept in ten-thousandths of its unit: the most precise that a
   coupon has."
  10000M)

(def ^:private largest (bigdec Long/MAX_VALUE))

(def ^:private grouped-form
  "A whole number with its thousands apart."
  #"[^.]{1,3}(?:\.[^.]{3})+")

(defn- in-units-of
  "Reads a number as how many of its smallest units it has, or returns nil when
   it is not one, or when it is larger than any coupon has."
  [units text]
  (when (re-matches #"[0-9.]*" text)
    (when-let [number (decimal/parse text)]
      (let [amount (.setScale ^BigDecimal (* number units)
                              0
                              RoundingMode/HALF_UP)]
        (when (<= amount largest)
          (.longValueExact amount))))))

(defn cents
  "Reads an amount with a point before the decimals, in cents, or returns nil.
   - text: the amount, such as 5.895"
  [text]
  (in-units-of cents-per-real text))

(defn quantity
  "Reads a quantity with a point before the decimals, in ten-thousandths of the
   unit, or returns nil.
   - text: the quantity, such as 0.558"
  [text]
  (in-units-of parts-per-unit text))

(defn from-page
  "Writes a number of a page, such as 1.234,5, with a point before the decimals.
   A few pages already have it, as in 1.0000.
   - text: the number, as the page writes it"
  [text]
  (let [[whole] (str/split text #"," 2)]
    (-> (if (re-matches grouped-form whole)
          (str/replace text "." "")
          text)
        (str/replace "," "."))))
