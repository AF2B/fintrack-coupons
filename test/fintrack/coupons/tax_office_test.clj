(ns fintrack.coupons.tax-office-test
  (:require
   [borba.railway :as railway]
   [clojure.string :as str]
   [clojure.test :refer [are deftest is]]
   [fintrack.coupons.government :as government]
   [fintrack.coupons.sample :as sample]
   [fintrack.coupons.tax-office :as tax-office])
  (:import
   (com.sun.net.httpserver HttpExchange HttpHandler HttpServer)
   (java.net InetAddress InetSocketAddress)))

(set! *warn-on-reflection* true)

(def ^:private closed-port 1)

;; Links

(deftest the-link-of-a-qr-code
  (are [link] (= sample/access-key (:access-key (tax-office/parse-link link)))
    (str " " sample/link " ")
    (str "http://www.fazenda.pr.gov.br/nfce/qrcode?chNFe=" sample/access-key
         "&nVersao=100")))

(deftest the-link-is-written-again-without-a-raw-bar
  (is (= (str "https://www.nfce.fazenda.sp.gov.br/qrcode?p=" sample/access-key
              "%7C2%7C1")
         (str (:address (tax-office/parse-link sample/link))))))

(deftest another-link-is-refused
  (are [link] (nil? (tax-office/parse-link link))
    (str "https://example.com/?p=" sample/access-key)
    (str "https://sp.gov.br.example.com/?p=" sample/access-key)
    (str "https://evilgov.br/?p=" sample/access-key)
    (str "https://www.nfce.fazenda.sp.gov.br:22/?p=" sample/access-key)
    (str "https://a:b@www.nfce.fazenda.sp.gov.br/?p=" sample/access-key)
    (str "file://x.gov.br/etc/passwd?p=" sample/access-key)
    (str "http://169.254.169.254/?p=" sample/access-key)
    "https://www.nfce.fazenda.sp.gov.br/qrcode"
    (str "https://www.nfce.fazenda.sp.gov.br/qrcode?p="
         (subs sample/access-key 0 43) "X")
    "::"
    sample/access-key
    ""
    "https://x.gov.br/?p=%zz"
    (str "https://x.gov.br/" sample/access-key)
    (str "https://x .gov.br/?p=" sample/access-key)))

(deftest only-the-internet-is-public
  (are [address] (not (government/public? (InetAddress/getByName address)))
    "127.0.0.1"
    "10.0.0.1"
    "100.64.0.1"
    "172.16.0.1"
    "172.31.255.255"
    "192.168.0.1"
    "169.254.169.254"
    "198.19.0.1"
    "224.0.0.1"
    "255.255.255.255"
    "0.0.0.0"
    "::1")
  (are [address] (government/public? (InetAddress/getByName address))
    "200.1.2.3"
    "100.128.0.1"
    "172.32.0.1"
    "198.20.0.1"))

;; Visits

(defn- page-at
  "Visits the link of the samples in whatever listens on a port of this machine,
   and returns the page, as a text, or the cause of the failure."
  [port]
  (let [office (government/connect
                (fn [_host _port]
                  (InetSocketAddress. "127.0.0.1" (int port))))
        link   (tax-office/parse-link
                (str/replace sample/link "https" "http"))]
    (try
      (let [answer  (government/open office (:address link))
            content (railway/unwrap answer)]
        (if (railway/left? answer)
          (:cause content)
          (String. ^bytes content "UTF-8")))
      (finally
        (government/disconnect! office)))))

(defn- visiting
  "Visits a server that answers as a function of the request tells: its :status,
   its :headers and its :body."
  [answer]
  (let [server (HttpServer/create (InetSocketAddress. "127.0.0.1" 0) 0)]
    (.createContext
     server
     "/"
     (reify HttpHandler
       (handle [_ exchange]
         (let [{:keys [status headers ^String body]}
               (answer {:uri     (str (.getRequestURI exchange))
                        :cookies (.getFirst (.getRequestHeaders exchange)
                                            "Cookie")})
               content (.getBytes (or body "") "UTF-8")]
           (doseq [[header value] headers]
             (.set (.getResponseHeaders exchange) header value))
           (.sendResponseHeaders exchange status (count content))
           (with-open [out (.getResponseBody ^HttpExchange exchange)]
             (.write out content))))))
    (.start server)
    (try
      (page-at (.getPort (.getAddress server)))
      (finally
        (.stop server 0)))))

(defn- redirecting
  "Returns an office that leads to a place and answers only there."
  [place]
  (fn [{:keys [uri cookies]}]
    (if (str/starts-with? uri "/page")
      {:status 200 :body (str "page " cookies)}
      {:status  302
       :headers {"Location" place "Set-Cookie" "session=1; Path=/"}})))

(deftest an-office-shows-the-page
  (is (= (str "/qrcode?p=" sample/access-key "%7C2%7C1")
         (visiting (fn [{:keys [uri]}] {:status 200 :body uri})))))

(deftest a-redirect-is-followed-in-the-same-office
  (are [place] (= "page session=1" (visiting (redirecting place)))
    "/page"
    "page?a=1|2"
    "http://www.nfce.fazenda.sp.gov.br/page"))

(deftest a-redirect-to-another-place-is-not-followed
  (is (= "it leads to another site"
         (visiting (redirecting "http://169.254.169.254/page"))))
  (is (= "it leads to too many addresses"
         (visiting (redirecting "/other")))))

(deftest an-office-that-fails-tells-only-why
  (is (= "status 502" (visiting (constantly {:status 502}))))
  (is (= "ConnectException" (page-at closed-port))))

(deftest a-long-page-is-cut
  (is (= (* 2 1024 1024)
         (count (visiting
                 (constantly {:status 200
                              :body   (str/join (repeat 3000000 "a"))}))))))

(deftest a-name-of-this-machine-is-not-visited
  (let [office (government/connect)]
    (try
      (is (= (railway/failure :unavailable
                              {:cause "it leads to another site"})
             (government/open office (java.net.URI. "http://localhost/"))))
      (finally
        (government/disconnect! office)))))
