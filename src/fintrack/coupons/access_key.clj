(ns fintrack.coupons.access-key
  "The access key: the 44 characters that identify a fiscal document in the
   whole country. A key is a text without spaces, with the right check digit."
  (:require
   [clojure.string :as str]))

(def ^:private modulus 11)

(def ^:private weights
  "Each character has a weight, over and over again, from the last one."
  (cycle (range 2 10)))

(def ^:private max-candidates
  "A page that is only digits would have a candidate at each of them."
  1000)

(def ^:private key-form
  "The date and the place are digits. The number of the company, in the middle,
   has letters since 2026."
  #"[0-9]{6}[0-9A-Z]{12}[0-9]{26}")

(def ^:private candidate-form
  "What may be a key at some place of a text, in groups of four characters. It
   looks ahead because the candidates overlap: a year right before the key looks
   like its first group."
  #"(?=((?:[0-9A-Z]{4} ?){10}[0-9A-Z]{4}))[0-9]")

(defn- digit-value
  "Returns how much a character counts. A letter counts from the same place as a
   digit."
  [character]
  (- (int character) (int \0)))

(defn- check-digit
  [body]
  (let [total     (reduce + (map * weights (map digit-value (reverse body))))
        remainder (mod total modulus)]
    (if (<= remainder 1)
      0
      (- modulus remainder))))

(defn parse
  "Reads a key, with or without spaces, or returns nil when it is not one.
   - text: any text"
  [text]
  (let [compact (str/replace text " " "")]
    (when (and (re-matches key-form compact)
               (= (check-digit (butlast compact))
                  (digit-value (last compact))))
      compact)))

(defn find-in
  "Returns the first key that a text has, or nil.
   - text: any text, where the key may be in groups of four characters"
  [text]
  (->> (re-seq candidate-form text)
       (take max-candidates)
       (some (comp parse second))))
