(ns fintrack.coupons.page
  "Reads the page that a tax office shows for a coupon. The offices of most
   states share the same one."
  (:require
   [clojure.string :as str]
   [fintrack.calendar :as calendar]
   [fintrack.coupons.access-key :as access-key]
   [fintrack.coupons.coupon :as coupon]
   [fintrack.coupons.markup :as markup]
   [fintrack.coupons.number :as number]))

(def ^:private part-names
  "What an element of the page tells, by the name that the page gives to it."
  [["txtTopo" :store]
   ["txtTit" :description]
   ["RCod" :code]
   ["Rqtd" :quantity]
   ["RUN" :unit]
   ["RvlUnit" :unit-price]
   ["valor" :item-total]
   ["txtMax" :paid]])

(def ^:private heading-name
  "The heading above a total has the name of a description too."
  "noWrap")

(def ^:private max-parts
  "More than the largest coupon has."
  10000)

(defn- part-of
  "Returns what an element with some names tells, or nil."
  [names]
  (when-not (names heading-name)
    (some (fn [[part-name part]]
            (when (names part-name) part))
          part-names)))

(defn- last-of
  "Returns the text of the last element that tells something, or nil."
  [part parts]
  (->> parts
       (filter #(= part (first %)))
       last
       second))

(defn- items-of
  "Returns the parts of each item. A description starts it, and what comes next
   belongs to it."
  [parts]
  (let [description? #(= :description (first %))]
    (lazy-seq
     (when-let [[start & following] (seq (drop-while (complement description?)
                                                     parts))]
       (let [[item others] (split-with (complement description?) following)]
         (cons (cons start item) (items-of others)))))))

(defn- after-label
  "Takes 123 from (Código: 123 )."
  [written]
  (let [[label value] (str/split written #":" 2)]
    (str/replace (or value label "") #"^[ ()]+|[ ()]+$" "")))

(defn- amount
  "Reads an amount of the page, which is zero when the page does not have it."
  [written]
  (number/cents (number/from-page (or written "0"))))

(defn- item
  "Returns what the parts of an item tell, or nil when a number cannot be read."
  [[[_ description] & parts]]
  (let [value-of   #(some-> (last-of % parts) after-label)
        quantity   (some-> (value-of :quantity)
                           number/from-page
                           number/quantity)
        unit-price (amount (value-of :unit-price))
        total      (amount (value-of :item-total))]
    (when (and quantity unit-price total)
      {:description      description
       :code             (or (value-of :code) "")
       :quantity-e4      quantity
       :unit             (or (value-of :unit) "")
       :unit-price-cents unit-price
       :total-cents      total})))

(def ^:private issue-heading
  "How the heading of the day starts, as in Emissão: 15/04/2026."
  #"Emiss")

(def ^:private day-form
  "The rest of that heading, and the day."
  #"^[\p{L} :]*([0-9]{2})/([0-9]{2})/([0-9]{4})")

(defn- issued-on
  "Returns the day of the purchase, or nil."
  [text]
  (some (fn [following]
          (when-let [[_ day month year] (re-find day-form following)]
            (calendar/parse-date (str year "-" month "-" day))))
        (rest (str/split text issue-heading))))

(defn read-page
  "Returns the coupon of a page, or nil when a part of it is missing.
   - known-key: the access key that the link already told, which wins, or nil
   - content: the page"
  [known-key content]
  ;; The markup is read twice so that it is never in the memory as a whole.
  (let [text      (markup/visible-text (markup/parse-page content))
        found-key (or known-key (access-key/find-in text))
        date      (issued-on text)
        parts     (->> (markup/parse-page content)
                       (markup/elements-of part-of)
                       (into [] (take max-parts)))
        store     (last-of :store parts)
        total     (some-> (last-of :paid parts)
                          number/from-page
                          number/cents)
        items     (mapv item (items-of parts))]
    (when (and found-key store date total (every? some? items))
      (coupon/checked {:access-key  found-key
                       :store       store
                       :date        date
                       :total-cents total
                       :items       items}))))
