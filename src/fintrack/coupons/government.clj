(ns fintrack.coupons.government
  "Opens public pages of the government, and nothing else: no address takes the
   service to another site, nor to this machine or network.

   A visit returns the bytes of the page, or a failure with the :cause. The
   cause never has the address, which tells the purchase."
  (:require
   [borba.railway :as railway]
   [clojure.string :as str]
   [integrant.core :as ig])
  (:import
   (java.io IOException)
   (java.net CookieManager Inet4Address InetAddress InetSocketAddress URI
             URISyntaxException URLEncoder)
   (java.nio ByteBuffer)
   (java.nio.charset StandardCharsets)
   (java.util.concurrent ExecutionException Semaphore TimeUnit TimeoutException)
   (java.util.function Consumer)
   (org.eclipse.jetty.client HttpClient InputStreamResponseListener Request)
   (org.eclipse.jetty.http HttpCookieStore$Empty HttpField HttpFields
                           HttpFields$Mutable)
   (org.eclipse.jetty.util Promise SocketAddressResolver)))

(set! *warn-on-reflection* true)

(def ^:private user-agent "coupon-reader/1.0")
(def ^:private max-redirects 5)
(def ^:private max-page-bytes (* 2 1024 1024))
(def ^:private visit-limit-ms 15000)

(def ^:private max-visits
  "How many pages are open at the same time. It keeps the service a polite
   visitor."
  8)

(def ^:private ports
  "The only port that each protocol may use."
  {"http" 80 "https" 443})

(def ^:private government-host
  "Only a public body can register a name that ends like this, so no link takes
   the service anywhere else."
  #"(?i)[a-z0-9.-]*\.gov\.br")

(def ^:private reserved-networks
  "The addresses that are not in the internet: this machine, private networks
   and what has no single owner."
  ["0.0.0.0/8" "10.0.0.0/8" "100.64.0.0/10" "127.0.0.0/8" "169.254.0.0/16"
   "172.16.0.0/12" "192.0.0.0/24" "192.168.0.0/16" "198.18.0.0/15"
   "224.0.0.0/3"])

;; Addresses

(defn government?
  "Tells whether an address is in a site of the government.
   - address: a URI"
  [^URI address]
  (let [port (ports (.getScheme address))
        host (.getHost address)]
    (boolean (and port
                  host
                  (nil? (.getUserInfo address))
                  (re-matches government-host host)
                  (contains? #{-1 port} (.getPort address))))))

(defn- address-number
  [^InetAddress address]
  (.getInt (ByteBuffer/wrap (.getAddress address))))

(def ^:private reserved-ranges
  "The first bits of each reserved network, and how many others there are."
  (mapv (fn [network]
          (let [[address size] (str/split network #"/")
                others         (- Integer/SIZE (parse-long size))]
            [(bit-shift-right (address-number (InetAddress/getByName address))
                              others)
             others]))
        reserved-networks))

(defn public?
  "Tells whether an address is in the internet, and not in this machine or
   network.
   - address: an InetAddress"
  [address]
  (and (instance? Inet4Address address)
       (let [number (address-number address)]
         (not-any? (fn [[prefix others]]
                     (= prefix (bit-shift-right number others)))
                   reserved-ranges))))

(defn- unavailable
  [cause]
  (railway/failure :unavailable {:cause cause}))

(defn- public-address
  "Returns the address that a name really has, or throws when it is not public,
   whatever the name means."
  [^String host port]
  (if-let [address (first (filter public? (InetAddress/getAllByName host)))]
    (InetSocketAddress. ^InetAddress address (int port))
    (throw (ex-info "the address is not public"
                    {:cause "its address is not public"}))))

;; Visiting

(defn- resolver
  "Makes the client connect to the address that a function chooses for a name."
  [^HttpClient client address-of]
  (reify SocketAddressResolver
    (resolve [_ host port found]
      (.execute (.getExecutor client)
                (fn []
                  (try
                    (.succeeded ^Promise found [(address-of host port)])
                    (catch Exception failure
                      (.failed ^Promise found failure))))))))

(defn connect
  "Returns what visits the sites of the government.
   - address-of: a function of a name and a port that returns the
     InetSocketAddress to connect to (default: the public one)"
  ([]
   (connect public-address))
  ([address-of]
   (let [client (HttpClient.)]
     (.setSocketAddressResolver client (resolver client address-of))
     (.setHttpCookieStore client (HttpCookieStore$Empty.))
     (.setUserAgentField client (HttpField. "User-Agent" ^String user-agent))
     (.start client)
     {:client client :places (Semaphore. max-visits)})))

(defn disconnect!
  "Ends every visit.
   - government: what `connect` returned"
  [government]
  (.stop ^HttpClient (:client government)))

(defn- cause-of
  "Tells what went wrong, without the message, which may have the address."
  [failure]
  (let [causes (take-while some? (iterate ex-cause failure))]
    (or (some (comp :cause ex-data) causes)
        (when (some #(instance? TimeoutException %) causes)
          "it took too long")
        (.getSimpleName (class (last causes))))))

(defn- headers-of
  "Returns the headers of an answer, as the manager of the cookies takes them."
  [^HttpFields fields]
  (into {}
        (map (fn [header] [header (.getValuesList fields ^String header)]))
        (.getFieldNamesCollection fields)))

(defn- answer-of
  "Asks for an address once, and returns the :status, the :location and the
   :page of the answer."
  [^HttpClient client
   ^CookieManager cookies
   ^URI address
   time-left-ms]
  (let [listener (InputStreamResponseListener.)
        written  (get (.get cookies address {}) "Cookie")
        request  (-> (.newRequest client address)
                     (.followRedirects false)
                     (.timeout time-left-ms TimeUnit/MILLISECONDS))]
    (when (seq written)
      (.headers ^Request request
                (reify Consumer
                  (accept [_ headers]
                    (.put ^HttpFields$Mutable headers
                          "Cookie"
                          ^String (str/join "; " written))))))
    (.send ^Request request listener)
    (let [response (.get listener time-left-ms TimeUnit/MILLISECONDS)
          headers  (.getHeaders response)]
      (.put cookies address (headers-of headers))
      (with-open [content (.getInputStream listener)]
        {:status   (.getStatus response)
         :location (.get headers "Location")
         :page     (.readNBytes content max-page-bytes)}))))

(defn- escaped
  "Returns an address where what no address may have is written by its number."
  [location]
  (str/replace location
               #"[^A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+"
               #(URLEncoder/encode ^String % StandardCharsets/UTF_8)))

(defn- following
  "Returns the address that an answer leads to, or nil when it is not valid."
  [^URI address location]
  (try
    (.resolve address (URI. (escaped location)))
    (catch URISyntaxException _
      nil)))

(def ^:private redirects #{301 302 303 307 308})

(defn- visit
  [client address]
  (let [cookies  (CookieManager.)
        deadline (+ (System/nanoTime) (* visit-limit-ms 1000000))]
    (loop [^URI address address
           redirects-left max-redirects]
      (let [time-left-ms (quot (- deadline (System/nanoTime)) 1000000)]
        (cond
          (nil? address)
          (unavailable "it leads to an address that is not valid")

          (not (government? address))
          (unavailable "it leads to another site")

          (neg? redirects-left)
          (unavailable "it leads to too many addresses")

          (not (pos? time-left-ms))
          (unavailable "it took too long")

          :else
          (let [{:keys [status location page]}
                (answer-of client cookies address time-left-ms)]
            (cond
              (and location (redirects status))
              (recur (following address location) (dec redirects-left))

              (<= 200 status 299)
              (railway/right page)

              :else
              (unavailable (str "status " status)))))))))

(defn open
  "Returns the page of an address, as bytes, or the failure. A page longer than
   any coupon is cut.
   - government: what `connect` returned
   - address: a URI"
  [government address]
  (let [{:keys [client places]} government]
    (if (.tryAcquire ^Semaphore places visit-limit-ms TimeUnit/MILLISECONDS)
      (try
        (visit client address)
        (catch ExecutionException failure
          (unavailable (cause-of failure)))
        (catch TimeoutException failure
          (unavailable (cause-of failure)))
        (catch IOException failure
          (unavailable (cause-of failure)))
        (finally
          (.release ^Semaphore places)))
      (unavailable "there are too many visits"))))

(defmethod ig/init-key :fintrack.coupons/government
  [_ _options]
  (connect))

(defmethod ig/halt-key! :fintrack.coupons/government
  [_ government]
  (disconnect! government))
