(ns fintrack.coupons.reading
  "Finds the coupon in a content, whatever it is."
  (:require
   [fintrack.coupons.document :as document]
   [fintrack.coupons.page :as page])
  (:import
   (java.nio ByteBuffer)
   (java.nio.charset CharacterCodingException StandardCharsets)))

(set! *warn-on-reflection* true)

(defn- decoded
  "Reads bytes as UTF-8, or as Latin-1 when they are not."
  [^bytes content]
  (try
    (str (.decode (.newDecoder StandardCharsets/UTF_8)
                  (ByteBuffer/wrap content)))
    (catch CharacterCodingException _
      (String. content StandardCharsets/ISO_8859_1))))

(defn read-coupon
  "Returns the coupon of the page of a tax office, or of the XML of a fiscal
   document, or nil when a part of it is missing.
   - known-key: the access key that the link already told, which wins, or nil
   - content: bytes, in UTF-8 or in Latin-1"
  [known-key content]
  (let [text (decoded content)]
    (if (document/document? text)
      (some-> (document/read-document text)
              (cond-> known-key (assoc :access-key known-key)))
      (page/read-page known-key text))))
