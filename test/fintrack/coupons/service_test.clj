(ns fintrack.coupons.service-test
  (:require
   [borba.railway :as railway]
   [clojure.test :refer [deftest is]]
   [fintrack.coupons.central-bank :as central-bank]
   [fintrack.coupons.sample :as sample]
   [fintrack.service.testing :as testing]))

(def ^:private page
  (railway/right (sample/utf-8 sample/page)))

(def ^:private no-page
  (railway/right (sample/utf-8 "")))

(def ^:private down
  (railway/failure :unavailable {:cause "refused"}))

(def ^:private published
  (central-bank/parse-series
   (sample/utf-8 "[{\"data\":\"01/08/2026\",\"valor\":\"-0.32\"}]")))

(defn- served
  "Runs a scenario, a function of somebody, with an office and a central bank
   that always answer the same."
  [{:keys [office bank]
    :or   {office no-page bank published}}
   scenario]
  (testing/serving
   {:source "fintrack/coupons/config.edn"
    :change #(-> %
                 (update :ig/system
                         dissoc
                         :fintrack.coupons/government
                         :fintrack.coupons/tax-office
                         :fintrack.coupons/central-bank)
                 (update-in [:ig/system :service/components]
                            assoc
                            :tax-office {:page (constantly office)}
                            :central-bank {:inflation (constantly bank)}))}
   (fn [{:keys [address]}]
     (scenario (testing/new-person address)))))

(defn- send-link
  [person link]
  (testing/ask person :post "/coupons/link" {:link link}))

(defn- inflation
  "Asks for the official inflation."
  [person]
  (testing/ask person :get "/coupons/official-inflation"))

(deftest the-link-of-a-coupon-gives-the-purchase
  (served {:office page}
          (fn [person]
            (is (= {:access_key  sample/access-key
                    :store       "MERCADO FICTÍCIO LTDA"
                    :date        "2026-04-15"
                    :total_cents 104000
                    :items       [{:description      "CAFE TORRADO 500G"
                                   :code             "0123"
                                   :quantity_e4      20000
                                   :unit             "UN"
                                   :unit_price_cents 1890
                                   :total_cents      3780}
                                  {:description      "BANANA PRATA"
                                   :code             "77"
                                   :quantity_e4      5580
                                   :unit             "KG"
                                   :unit_price_cents 700
                                   :total_cents      390}]}
                   (testing/data (send-link person sample/link)))))))

(deftest the-file-of-a-coupon-gives-the-purchase
  (served {}
          (fn [person]
            (is (= "MERCADO FICTÍCIO LTDA"
                   (:store (testing/data (testing/ask person
                                                      :post
                                                      "/coupons/file"
                                                      sample/page))))))))

(deftest an-office-without-the-coupon-is-not-a-wrong-link
  (doseq [office [(railway/right
                   (sample/utf-8 "<html>Digite os caracteres da imagem</html>"))
                  down]]
    (served {:office office}
            (fn [person]
              (is (= [502 "tax_office_unavailable"]
                     (testing/refusal (send-link person sample/link))))))))

(deftest what-is-not-the-link-of-a-coupon-is-refused
  (served {:office page}
          (fn [person]
            (is (= [422 "invalid_coupon_link"]
                   (testing/refusal (send-link person "https://example.com"))))
            (is (= [422 "invalid_coupon_link"]
                   (testing/refusal (testing/ask person
                                                 :post
                                                 "/coupons/link"
                                                 {}))))
            (is (= 400
                   (:status (testing/ask person :post "/coupons/link" "x")))))))

(deftest what-is-not-a-coupon-is-refused
  (served {}
          (fn [person]
            (is (= [422 "unreadable_coupon"]
                   (testing/refusal (testing/ask person
                                                 :post
                                                 "/coupons/file"
                                                 "x"))))
            (is (= 413
                   (:status (testing/ask person
                                         :post
                                         "/coupons/file"
                                         (byte-array (* 5 1024 1024)))))))))

(deftest the-official-inflation-of-each-month
  (served {}
          (fn [person]
            (is (= [{:month "2026-08" :change_bp -32}]
                   (testing/data (inflation person)))))))

(deftest a-central-bank-that-does-not-answer
  (served {:bank down}
          (fn [person]
            (is (= [502 "index_unavailable"]
                   (testing/refusal (inflation person)))))))

(deftest nobody-is-refused
  (served {}
          (fn [person]
            (is (= [401 "unauthenticated"]
                   (testing/refusal (inflation (dissoc person :owner))))))))
