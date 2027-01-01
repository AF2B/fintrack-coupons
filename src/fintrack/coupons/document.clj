(ns fintrack.coupons.document
  "Reads the XML of a fiscal document, which a store sends or a tax office
   returns. It also has who bought it, and that part is never read."
  (:require
   [clojure.string :as str]
   [fintrack.calendar :as calendar]
   [fintrack.coupons.access-key :as access-key]
   [fintrack.coupons.coupon :as coupon]
   [fintrack.coupons.markup :as markup]
   [fintrack.coupons.number :as number]
   [fintrack.text :as text]))

(def ^:private document-element "infNFe")
(def ^:private key-prefix "NFe")
(def ^:private date-length (count "2026-04-15"))

(defn document?
  "Tells whether a content has a fiscal document. A script may have its name
   alone.
   - content: any text"
  [content]
  (str/includes? content (str "<" document-element)))

(defn- text-at
  "Returns the text of an element, by the names of the ones that it is in, or
   nil."
  [path content]
  (some-> (reduce (fn [found tag-name]
                    (some->> found (markup/inside tag-name) first))
                  content
                  path)
          markup/visible-text))

(defn- item
  "Returns what a product of the document tells, or nil when a number cannot be
   read."
  [product]
  (let [field      #(text-at [%] product)
        quantity   (some-> (field "qCom") number/quantity)
        unit-price (some-> (field "vUnCom") number/cents)
        price      (some-> (field "vProd") number/cents)
        discount   (number/cents (or (field "vDesc") "0"))]
    (when (and quantity unit-price price discount)
      {:description      (or (field "xProd") "")
       :code             (or (field "cProd") "")
       :quantity-e4      quantity
       :unit             (or (field "uCom") "")
       :unit-price-cents unit-price
       :total-cents      (- price discount)})))

(defn read-document
  "Returns the coupon of a document, or nil when a part of it is missing.
   - content: the XML"
  [content]
  (let [xml        (markup/parse-xml content)
        identifier (or (markup/attribute-of document-element "Id" xml) "")
        document   (first (markup/inside document-element xml))
        found-key  (access-key/parse (or (text/without-prefix identifier
                                                              key-prefix)
                                         identifier))
        store      (text-at ["emit" "xNome"] document)
        date       (some-> (text-at ["ide" "dhEmi"] document)
                           (text/at-most date-length)
                           calendar/parse-date)
        total      (some-> (text-at ["total" "ICMSTot" "vNF"] document)
                           number/cents)
        items      (into []
                         (comp (mapcat #(markup/inside "prod" %)) (map item))
                         (markup/inside "det" document))]
    (when (and found-key store date total (every? some? items))
      (coupon/checked {:access-key  found-key
                       :store       store
                       :date        date
                       :total-cents total
                       :items       items}))))
