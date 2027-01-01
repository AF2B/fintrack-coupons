(ns fintrack.coupons.sample
  "A purchase that never happened, in a store that does not exist, in the two
   forms that the service reads."
  (:require
   [clojure.java.io :as io]
   [clojure.string :as str]
   [fintrack.coupons.access-key :as access-key]))

(set! *warn-on-reflection* true)

(defn with-digit
  "Returns a key completed with its check digit.
   - body: its first 43 characters"
  [body]
  (some #(access-key/parse (str body %)) (range 10)))

(def access-key
  "The access key of the purchase."
  (with-digit "3526040000000000019165001000000042100000001"))

(defn- sample
  [file-name]
  (-> (io/resource (str "fintrack/coupons/" file-name))
      slurp
      (str/replace "KEY" access-key)))

(def page
  "The page of a tax office."
  (sample "page.html"))

(def document
  "The XML of the fiscal document."
  (sample "document.xml"))

(def link
  "The address that the QR code has."
  (str "https://www.nfce.fazenda.sp.gov.br/qrcode?p=" access-key "|2|1"))

(defn utf-8
  "Returns the bytes of a text.
   - text: any text"
  ^bytes [text]
  (.getBytes ^String text "UTF-8"))
