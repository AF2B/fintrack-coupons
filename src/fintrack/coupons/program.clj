(ns fintrack.coupons.program
  "The program of the service: what it is called, and where its configuration
   is. It reads the fiscal coupon of a purchase: the store, the day and every
   item. It keeps nothing, and never returns who bought it. It also brings the
   official inflation."
  (:gen-class)
  (:require
   [fintrack.service.program :as program]))

(def service
  "The service, as a program with several of them takes it."
  {:name    "coupons"
   :summary "Fiscal coupons"
   :config  "fintrack/coupons/config.edn"})

(defn -main
  "Runs the service alone.
   - arguments: the words of the command line"
  [& arguments]
  (program/start {:version "development" :services [service]} arguments))
