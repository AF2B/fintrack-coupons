(ns fintrack.coupons.coupon
  "A purchase, as the store declared it to the tax office. It is a map:
   - :access-key, the one of the document
   - :store, :date
   - :total-cents, what was paid, after every discount
   - :items, each one with its :description, its :code, which is the one of the
     store, its :quantity-e4, in ten-thousandths of its :unit, its
     :unit-price-cents and its :total-cents. The price of a unit is rounded to
     the cent: fuel, for instance, has a third digit

   It never tells who bought it."
  (:require
   [fintrack.money :as money]))

(def ^:private max-items 1000)
(def ^:private max-letters 200)
(def ^:private max-quantity-e4 (* 100000 10000))
(def ^:private max-unit-price-cents 100000000)

(defn- short-text?
  [text]
  (<= (count text) max-letters))

(defn- title?
  [text]
  (<= 1 (count text) max-letters))

(defn- complete-item?
  "An item may cost nothing, such as a gift."
  [{:keys [description
           code
           quantity-e4
           unit
           unit-price-cents
           total-cents]}]
  (and (title? description)
       (short-text? code)
       (short-text? unit)
       (<= 1 quantity-e4 max-quantity-e4)
       (<= 0 unit-price-cents max-unit-price-cents)
       (<= 0 total-cents money/max-amount)))

(defn checked
  "Returns the coupon when it is complete and its values are the ones that the
   ledger accepts, or nil.
   - coupon: what was read"
  [coupon]
  (let [{:keys [store total-cents items]} coupon]
    (when (and (title? store)
               (<= 1 total-cents money/max-amount)
               (<= 1 (count items) max-items)
               (every? complete-item? items))
      coupon)))
