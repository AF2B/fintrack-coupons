(ns fintrack.coupons.markup
  "Finds the parts of a page or of an XML. A page does not need to be well
   formed.

   A markup is a lazy sequence of tags and of what is between them:
     {:kind :open :tag \"span\" :attributes {\"class\" \"price\"}}
     {:kind :text :text \"18,90\"}
     {:kind :close :tag \"span\"}"
  (:require
   [clojure.edn :as edn]
   [clojure.java.io :as io]
   [clojure.string :as str]
   [fintrack.text :as text]))

(set! *warn-on-reflection* true)

(def ^:private max-part-letters
  "More than any part of a coupon has. Without a limit, elements inside each
   other would keep the same long text many times."
  4096)

(def ^:private max-part-tags
  "How far an element that is never closed goes. Without a limit, a page that
   closes nothing would be read once for each element."
  128)

;; Characters

(def ^:private entities
  (edn/read-string (slurp (io/resource "fintrack/coupons/entities.edn"))))

(def ^:private entity-form
  #"&(?:#[xX]([0-9a-fA-F]{1,6})|#([0-9]{1,7})|([A-Za-z][A-Za-z0-9]*));?")

(defn- character
  "Returns the text of a code, or nil when no character has it."
  [code]
  (when (and code
             (Character/isValidCodePoint (int code))
             (not (<= (int Character/MIN_SURROGATE)
                      code
                      (int Character/MAX_SURROGATE))))
    (Character/toString (int code))))

(defn- decoded
  "Returns a text with the characters that it writes by name or by number."
  [written]
  (if (str/includes? written "&")
    (str/replace written
                 entity-form
                 (fn [[whole hexadecimal digits entity]]
                   (or (character (cond
                                    hexadecimal (Long/parseLong hexadecimal 16)
                                    digits      (parse-long digits)
                                    :else       (entities entity)))
                       whole)))
    written))

;; Tags

(def ^:private tag-form
  "What is between the signs of a tag: what closes an element, or what opens one
   and its attributes."
  #"(?s)(/?)([A-Za-z?!][^\s/>]*)(.*)")

(def ^:private attribute-form
  #"([^\s=/>]+)(?:\s*=\s*(?:\"([^\"]*)\"|'([^']*)'|([^\s>]*)))?")

(defn- attributes
  "Returns the attributes of a tag. The first one with a name wins."
  [written]
  (into {}
        (map (fn [[_ attribute double-quoted quoted bare]]
               [attribute (decoded (or double-quoted quoted bare ""))]))
        (reverse (re-seq attribute-form written))))

(defn- tags-of
  "Returns the tags that one written tag means, or nil when it is not one: <br/>
   opens and closes."
  [written]
  (when-let [[_ closing tag more] (re-matches tag-form written)]
    (if (seq closing)
      [{:kind :close :tag tag}]
      (cond-> [{:kind :open :tag tag :attributes (attributes more)}]
        (str/ends-with? more "/") (conj {:kind :close :tag tag})))))

(defn- tag-stop
  "Returns where a tag ends. The sign inside the value of an attribute, between
   quotes, does not end it. A tag that the content ends before closing goes
   until the end."
  [^String content start]
  (let [size (count content)]
    (loop [position (long start)
           quotes   nil
           previous nil]
      (if (= size position)
        size
        (let [letter (Character/valueOf (.charAt content position))]
          (cond
            (= quotes letter)
            (recur (inc position) nil letter)

            (some? quotes)
            (recur (inc position) quotes previous)

            (= \> letter)
            position

            (and (= \= previous) (or (= \" letter) (= \' letter)))
            (recur (inc position) letter previous)

            (text/space? letter)
            (recur (inc position) nil previous)

            :else
            (recur (inc position) nil letter)))))))

(defn- starts-tag?
  "Tells whether a place of a content has the start of a tag."
  [^String content start]
  (let [next-letter #(if (< % (count content)) (.charAt content (int %)) \<)
        after       (next-letter (inc start))]
    (and (= \< (.charAt content (int start)))
         (some? (re-matches #"[A-Za-z?!]"
                            (str (if (= \/ after)
                                   (next-letter (+ 2 start))
                                   after)))))))

(defn- text-stop
  "Returns where the text that starts at a place ends: at the next sign that may
   start a tag."
  [^String content start]
  (let [stop (.indexOf content "<" (int (inc start)))]
    (if (neg? stop) (count content) stop)))

(defn- markup-from
  [content start]
  (lazy-seq
   (when (< start (count content))
     (if (starts-tag? content start)
       (let [stop (tag-stop content start)]
         (concat (tags-of (subs content (inc start) stop))
                 (markup-from content (inc stop))))
       (let [stop (text-stop content start)]
         (cons {:kind :text :text (decoded (subs content start stop))}
               (markup-from content stop)))))))

(defn parse-xml
  "Returns the markup of an XML.
   - content: its text"
  [content]
  (markup-from content 0))

(def ^:private hidden-form
  "What a person does not see. Without an end, everything else is hidden, as in
   a browser."
  (re-pattern (str "(?is)"
                   "<script.*?(?:</script[^>]*>?|\\z)"
                   "|<style.*?(?:</style[^>]*>?|\\z)"
                   "|<!(?=--).*?(?:-->|\\z)")))

(defn parse-page
  "Returns the markup of a page, without its scripts, styles and comments. They
   leave before the tags are read because a script may have anything that looks
   like one.
   - content: its text"
  [content]
  (parse-xml (str/replace content hidden-form " ")))

;; Reading

(defn- visible
  "Returns a text where a control character is a space: nobody sees it, and the
   ledger does not keep it."
  [^String written]
  (let [letters (StringBuilder. written)]
    (dotimes [position (count written)]
      (when (Character/isISOControl (.charAt written position))
        (.setCharAt letters position \space)))
    (str letters)))

(defn visible-text
  "Returns what a person reads, in one line.
   - markup: the markup"
  [markup]
  (let [written (StringBuilder.)]
    (run! (fn [{:keys [kind text]}]
            (when (= :text kind)
              (.append written \space)
              (.append written ^String text)))
          markup)
    (text/squeeze (visible (str written)))))

(defn- content-of
  "Returns what is inside an element that has just been opened."
  [tag-name markup]
  (let [same? #(.equalsIgnoreCase ^String tag-name ^String (:tag %))]
    (loop [depth     1
           found     []
           remaining (take max-part-tags markup)]
      (if-let [{:keys [kind] :as current} (first remaining)]
        (let [deeper (long (cond
                             (= :text kind)        depth
                             (not (same? current)) depth
                             (= :open kind)        (inc depth)
                             :else                 (dec depth)))]
          (if (zero? deeper)
            found
            (recur deeper (conj found current) (rest remaining))))
        found))))

(defn- names-in
  "Returns the classes and the identifier of an element."
  [written-attributes]
  (into #{}
        (mapcat (fn [[attribute value]]
                  (when (#{"class" "id"} (text/lower attribute))
                    (str/split value #"\s+"))))
        written-attributes))

(defn elements-of
  "Returns the chosen elements of a page, in order, as pairs of what the
   function chose and the text of the element. An element inside a chosen one
   belongs to it, and is also listed. The text is empty when it is longer than
   any part of a coupon.
   - choose: a function of the set of the classes and the identifier of an
     element, which returns nil for one that does not matter
   - markup: the markup"
  [choose markup]
  (keep (fn [[{:keys [kind tag] :as current} & following]]
          (when (= :open kind)
            (when-let [part (choose (names-in (:attributes current)))]
              (let [found (visible-text (content-of tag following))]
                [part (if (<= (count found) max-part-letters) found "")]))))
        (take-while seq (iterate rest markup))))

(defn- opens?
  [tag-name {:keys [kind tag]}]
  (and (= :open kind) (= tag-name tag)))

(defn- closes?
  [tag-name {:keys [kind tag]}]
  (and (= :close kind) (= tag-name tag)))

(defn inside
  "Returns what is inside each element of an XML with a name, as markups.
   - tag-name: the name of the element
   - markup: the markup"
  [tag-name markup]
  (lazy-seq
   (when-let [[_ & following] (seq (drop-while (complement
                                                #(opens? tag-name %))
                                               markup))]
     (let [[content after] (split-with (complement #(closes? tag-name %))
                                       following)]
       (cons content (inside tag-name after))))))

(defn attribute-of
  "Returns the value of an attribute in the first element with a name, or nil.
   - tag-name: the name of the element
   - attribute: the name of the attribute
   - markup: the markup"
  [tag-name
   attribute
   markup]
  (get-in (first (filter #(opens? tag-name %) markup))
          [:attributes attribute]))
