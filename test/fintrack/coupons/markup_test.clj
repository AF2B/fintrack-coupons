(ns fintrack.coupons.markup-test
  (:require
   [clojure.string :as str]
   [clojure.test :refer [are deftest is]]
   [fintrack.coupons.markup :as markup]))

(defn- repeated
  [size text]
  (str/join (repeat size text)))

(defn- listed
  "Returns the texts of the elements that have the name x."
  [page]
  (map second (markup/elements-of #(% "x") (markup/parse-page page))))

(defn- seen
  [page]
  (markup/visible-text (markup/parse-page page)))

(deftest elements-are-found-by-their-names
  (are [page texts] (= texts (listed page))
    "<b class='x'>a<b>c</b>d</b>e"     ["a c d"]
    "<b class='x'>a<i id='x'>c</i></b>" ["a c" "c"]
    "<SPAN CLASS=\"y x\">a</span>b"     ["a"]
    "<b title='1 > 0' class=x>a</b>"    ["a"]
    "<b class='x'/>a"                   [""]))

(deftest a-person-sees-only-the-text
  (are [page text] (= text (seen page))
    (str "a<script>if (1<b) \"</b>\"</SCRIPT>b<!-- <b>c</b> -->d"
         "<style>e</style >f")
    "a b d f"

    "a<script>b"                      "a"
    "Caf&eacute;&nbsp;&#65;&amp;B"    "Café A&B"
    "&#x41;&#0;&#xD800;&nothing;&"    "A &#xD800;&nothing;&"
    "a\u0000b\u0085c\td"              "a b c d"
    "1 < 2"                           "1 < 2"
    "a<b"                             "a"))

(deftest a-long-text-inside-many-elements-is-not-kept
  (is (= (repeat 60 "")
         (listed (str (repeated 60 "<b class='x'>")
                      (repeated 1000000 "a"))))))

(deftest elements-that-are-never-closed-end
  (is (= 20000 (count (listed (repeated 20000 "<b class='x'>a"))))))

(deftest a-hostile-page-ends
  (are [piece] (string? (seen (repeated 300000 piece)))
    "<"
    "<a "
    "<a b=\""
    "</"
    "<!--"
    "<script"
    "\"'"
    "&#1;"))

(deftest elements-of-an-xml
  (is (= ["1" "3"]
         (map markup/visible-text
              (markup/inside "b" (markup/parse-xml
                                  "<a><b>1</b><c>2</c><b>3</b></a>"))))))
