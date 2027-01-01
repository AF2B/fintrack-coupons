(ns fintrack.coupons.tax-office
  "Visits the public page that the QR code of a coupon opens, in the site of the
   tax office of each state. It never solves a captcha nor signs in."
  (:require
   [clojure.string :as str]
   [fintrack.coupons.access-key :as access-key]
   [fintrack.coupons.government :as government]
   [fintrack.text :as text]
   [integrant.core :as ig])
  (:import
   (java.net URI URISyntaxException URLDecoder URLEncoder)
   (java.nio.charset StandardCharsets)))

(set! *warn-on-reflection* true)

(defn- address
  "Returns the address of a text, or nil."
  ^URI [^String written]
  (try
    (URI. written)
    (catch URISyntaxException _
      nil)))

(defn- decoded
  "Returns a part of a query without its escapes, or as it is when they are
   broken."
  [^String written]
  (try
    (URLDecoder/decode written StandardCharsets/UTF_8)
    (catch IllegalArgumentException _
      written)))

(defn- encoded
  [^String written]
  (str/replace (URLEncoder/encode written StandardCharsets/UTF_8) "+" "%20"))

(defn- parameters
  "Returns the parameters of a query, as pairs of a name and a value, which is
   nil when there is no sign between them."
  [query]
  (mapv (fn [parameter]
          (mapv decoded (str/split parameter #"=" 2)))
        (remove str/blank? (str/split query #"[&;]"))))

(defn- query
  [written]
  (str/join "&" (map #(str/join "=" (map encoded %)) written)))

(defn parse-link
  "Reads the address that the QR code of a coupon has: the :address to visit and
   the :access-key. It must be in a site of the government, and have a valid
   key. Returns nil for any other one.
   - written: the address"
  [written]
  (let [[site more] (str/split (text/strip written) #"\?" 2)
        given       (parameters (or more ""))
        found       (some->> given (keep second) (some access-key/find-in))
        ;; Written again because the QR code has a raw "|", which some offices
        ;; refuse.
        complete    (address (str site "?" (query given)))]
    (when (and found
               complete
               (not (str/includes? site "@"))
               (government/government? complete))
      {:address complete :access-key found})))

;; Who shows the page of a coupon, as functions that a test may replace:
;; - :page takes a link, and returns the bytes of the page, or a failure with
;; the   :cause
(defmethod ig/init-key :fintrack.coupons/tax-office
  [_ {:keys [government]}]
  {:page #(government/open government (:address %))})
