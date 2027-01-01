(ns fintrack.coupons.reading-test
  (:require
   [clojure.string :as str]
   [clojure.test :refer [are deftest is]]
   [clojure.test.check.clojure-test :as check]
   [clojure.test.check.generators :as gen]
   [clojure.test.check.properties :as prop]
   [fintrack.coupons.reading :as reading]
   [fintrack.coupons.sample :as sample])
  (:import
   (java.time LocalDate)))

(set! *warn-on-reflection* true)

(def ^:private tries 300)

(def ^:private another-key "52060433009911002506550120000007800267301615")

(defn- coupon-of
  [text]
  (reading/read-coupon nil (sample/utf-8 text)))

(defn- latin-1
  [text]
  (.getBytes ^String text "ISO-8859-1"))

(defn- purchase
  "Returns the purchase of the samples, with what was paid for all and for the
   coffee."
  [total coffee]
  {:access-key  sample/access-key
   :store       "MERCADO FICTÍCIO LTDA"
   :date        (LocalDate/parse "2026-04-15")
   :total-cents total
   :items       [{:description      "CAFE TORRADO 500G"
                  :code             "0123"
                  :quantity-e4      20000
                  :unit             "UN"
                  :unit-price-cents 1890
                  :total-cents      coffee}
                 {:description      "BANANA PRATA"
                  :code             "77"
                  :quantity-e4      5580
                  :unit             "KG"
                  :unit-price-cents 700
                  :total-cents      390}]})

(deftest the-purchase-is-read
  (is (= (purchase 104000 3780) (coupon-of sample/page)))
  (is (= (purchase 4000 3610) (coupon-of sample/document))
      "the discount of an item leaves its total"))

(deftest the-content-may-be-in-latin-1
  (are [content]
       (= "MERCADO FICTÍCIO LTDA"
          (:store (reading/read-coupon nil (latin-1 content))))
    sample/page
    sample/document))

(deftest the-key-of-the-link-completes-a-page-without-one
  (let [page (str/replace sample/page sample/access-key "")]
    (is (nil? (coupon-of page)))
    (is (= sample/access-key
           (:access-key (reading/read-coupon sample/access-key
                                             (sample/utf-8 page)))))))

(deftest the-key-of-the-link-wins
  (are [content]
       (= another-key
          (:access-key (reading/read-coupon another-key
                                            (sample/utf-8 content))))
    sample/page
    sample/document))

(deftest a-script-may-have-the-name-of-a-document
  (is (some? (coupon-of (str/replace sample/page
                                     "<script>"
                                     "<script>get('infNFe') && 1;")))))

(deftest an-incomplete-coupon-is-refused
  (are [content]
       (nil? (reading/read-coupon sample/access-key (sample/utf-8 content)))
    ""
    "<html><title>Request Rejected</title>The URL was rejected.</html>"
    (str/replace sample/page "\"txtTit\"" "\"x\"")
    (str/replace sample/page "15/04/2026" "31/02/2026")
    (str/replace sample/page "txtTopo" "x")
    (str/replace sample/page "txtMax" "x")
    (str/replace sample/page "0,558" "meio")
    (str/replace sample/page "0,558" "100001")
    (str/replace sample/page "BANANA" (str/join (repeat 201 "A")))
    (str/replace sample/page "0,558" "0")
    (str/replace sample/page "18,9<" "caro<")
    (subs sample/document 0 (quot (count sample/document) 2))
    (str/replace sample/document "NFe35" "NFe36")
    (str/replace sample/document "2026-04-15T" "T")
    (str/replace sample/document "40.00" "x")
    (str/replace sample/document "0.5580" "-1")))

(deftest it-never-repeats-who-bought
  (are [content]
       (not (re-find #"123\.456\.789-09|12345678909|PESSOA"
                     (pr-str (coupon-of content))))
    sample/page
    sample/document))

(defn- whole?
  [{:keys [access-key store total-cents items]}]
  (and (= 44 (count access-key))
       (seq store)
       (pos? total-cents)
       (seq items)
       (every? #(and (pos? (:quantity-e4 %))
                     (not (neg? (:total-cents %))))
               items)))

(check/defspec anything-changed-gives-a-complete-coupon-or-none tries
  (prop/for-all [content  (gen/elements [sample/page sample/document])
                 position (gen/double* {:min 0 :max 1 :NaN? false})
                 size     (gen/choose 0 40)
                 piece    (gen/vector
                           (gen/elements "<>/\"'= -!.,:0123456789abcdT&;\n")
                           0
                           20)]
    (let [start (long (* position (count content)))
          stop  (min (count content) (+ start size))
          found (coupon-of (str (subs content 0 start)
                                (str/join piece)
                                (subs content stop)))]
      (or (nil? found) (boolean (whole? found))))))
