-- | Checks how a coupon is read, the visits to a tax office and to the central bank, and the whole service.
module Main (main) where

import FinTrack.Coupons.CentralBankTest qualified
import FinTrack.Coupons.KeyTest qualified
import FinTrack.Coupons.MarkupTest qualified
import FinTrack.Coupons.NumberTest qualified
import FinTrack.Coupons.ReadingTest qualified
import FinTrack.Coupons.Sample (loadSamples)
import FinTrack.Coupons.ServiceTest qualified
import FinTrack.Coupons.TaxOfficeTest qualified
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main = do
  samples <- loadSamples
  defaultMain $
    testGroup
      "fintrack-coupons"
      [ FinTrack.Coupons.KeyTest.tests
      , FinTrack.Coupons.NumberTest.tests
      , FinTrack.Coupons.MarkupTest.tests
      , FinTrack.Coupons.ReadingTest.tests samples
      , FinTrack.Coupons.TaxOfficeTest.tests
      , FinTrack.Coupons.CentralBankTest.tests
      , FinTrack.Coupons.ServiceTest.tests samples
      ]
