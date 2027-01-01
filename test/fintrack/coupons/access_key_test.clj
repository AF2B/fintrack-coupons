(ns fintrack.coupons.access-key-test
  (:require
   [clojure.string :as str]
   [clojure.test :refer [are deftest is]]
   [clojure.test.check.clojure-test :as check]
   [clojure.test.check.generators :as gen]
   [clojure.test.check.properties :as prop]
   [fintrack.coupons.access-key :as access-key]
   [fintrack.coupons.sample :as sample]))

(def ^:private tries 200)

(def ^:private manual
  "The example of the manual of the tax offices."
  "52060433009911002506550120000007800267301615")

(defn- repeated
  [size letter]
  (str/join (repeat size letter)))

(defn- in-groups
  [written]
  (str/join " " (map str/join (partition-all 4 written))))

(deftest a-key-is-read-without-its-spaces
  (are [written] (= (str/replace written " " "") (access-key/parse written))
    manual
    "5206 0433 0099 1100 2506 5501 2000 0007 8002 6730 1615"
    (sample/with-digit (str "352607AB12CD34EF56"
                            (subs sample/access-key 18 43)))))

(deftest what-is-not-a-key-is-refused
  (are [written] (nil? (access-key/parse written))
    ""
    (subs sample/access-key 0 43)
    (repeated 44 "A")
    (repeated 44 "é")
    (repeated 44 "٣")))

(deftest a-key-is-found-right-after-another-number
  (is (= sample/access-key
         (access-key/find-in (str "Protocolo 10042 2026 "
                                  sample/access-key)))))

(deftest a-page-that-is-only-digits-ends
  (is (nil? (access-key/find-in (repeated 1000000 "1")))))

;; The remainders 0 and 1 have the same check digit, so a few changes are not
;; noticed. In the example of the manual, none of them is possible.
(check/defspec a-wrong-digit-is-always-noticed tries
  (prop/for-all [digit (gen/choose 0 9)]
    (let [changed (str (subs manual 0 43) digit)]
      (= (when (= manual changed) manual)
         (access-key/parse changed)))))

(check/defspec a-key-is-found-in-groups-whatever-is-around tries
  (prop/for-all [digits (gen/vector (gen/choose 0 9) 43)
                 before (gen/vector (gen/elements "abcdefghijklmnopqrstuvwxyz")
                                    0
                                    30)]
    (let [complete (sample/with-digit (str/join digits))]
      (= complete
         (access-key/find-in (str (str/join before) " "
                                  (in-groups complete) " fim"))))))
