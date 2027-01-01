(ns fintrack.coupons.api
  "What answers each route. The log never has the link nor the content: both
   tell what a person bought."
  (:require
   [borba.handlers.registry :as registry]
   [borba.railway :as railway]
   [fintrack.coupons.reading :as reading]
   [fintrack.coupons.tax-office :as tax-office]
   [fintrack.result :as result]
   [fintrack.service.fields :as fields]
   [fintrack.service.http :as http]
   [fintrack.service.log :as log]
   [fintrack.service.problem :as problem]))

(def ^:private megabyte (* 1024 1024))

(def ^:private invalid-link
  (problem/problem 422
                   "invalid_coupon_link"
                   "The link is not the one of a coupon"))

(def ^:private unreadable
  (problem/problem 422
                   "unreadable_coupon"
                   "The content is not a complete coupon"))

(def ^:private office-unavailable
  (problem/problem 502
                   "tax_office_unavailable"
                   "The tax office does not show the coupon"))

(def ^:private index-unavailable
  (problem/problem 502
                   "index_unavailable"
                   "The central bank does not answer"))

(def ^:private coupon-link
  "Reads the address that a QR code has."
  (fields/object {:link (fields/default fields/text "")}))

(defn- hidden
  "Returns the refusal of a page that does not show the coupon."
  [cause request-id]
  (log/warning "coupon not found in the tax office"
               {:cause cause :request-id request-id})
  (problem/refuse office-unavailable))

(defmethod registry/handler-body :coupons.coupon/from-link
  [_]
  {:kind :json :max-body-bytes megabyte})

(defmethod registry/handler :coupons.coupon/from-link
  [_ {{:keys [page]} :tax-office}]
  (http/owned
   (fn [{:keys [request-id] :as request}]
     (result/attempt [{:keys [link]} (http/body request coupon-link)
                      {:keys [access-key] :as found}
                      (or (tax-office/parse-link link)
                          (problem/refuse invalid-link))]
       (let [answer  (page found)
             content (railway/unwrap answer)]
         (if (railway/left? answer)
           (hidden (:cause content) request-id)
           ;; The page may ask for a captcha or for a login: a person has to
           ;; open it.
           (if-let [coupon (reading/read-coupon access-key content)]
             (http/ok coupon)
             (hidden "the page has no coupon" request-id))))))))

(defmethod registry/handler-body :coupons.coupon/from-file
  [_]
  {:kind :bytes :max-body-bytes (* 2 megabyte)})

(defmethod registry/handler :coupons.coupon/from-file
  [_ _components]
  (http/owned
   (fn [{:keys [body-bytes]}]
     (if-let [coupon (reading/read-coupon nil body-bytes)]
       (http/ok coupon)
       (problem/refuse unreadable)))))

(defmethod registry/handler :coupons.inflation/official
  [_ {{:keys [inflation]} :central-bank}]
  (http/owned
   (fn [{:keys [request-id]}]
     (let [answer (inflation)
           series (railway/unwrap answer)]
       (if (railway/left? answer)
         (do (log/warning "central bank did not answer"
                          {:cause (:cause series) :request-id request-id})
             (problem/refuse index-unavailable))
         (http/ok series))))))
