-- | Measures the reading of a coupon, and of the pages made to be slow.
module Main (main) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.ByteString.Char8 qualified as Chars
import Data.Maybe (isJust)
import FinTrack.Coupons.Reading (readCoupon)
import Test.Tasty.Bench (bench, bgroup, defaultMain, whnf)

main :: IO ()
main = do
  page <- Bytes.readFile "test/data/page.html"
  defaultMain
    [ bgroup
        "read"
        [ bench "a page of an office" (whnf isRead page)
        , bench "4 MB of tags" (whnf isRead (filled "<a>"))
        , bench "4 MB of elements inside each other" (whnf isRead (filled "<b class=\"valor\">1"))
        , bench "4 MB of digits" (whnf isRead (filled "1"))
        , bench "4 MB of scripts that do not end" (whnf isRead (filled "<script"))
        ]
    ]
 where
  isRead = isJust . readCoupon Nothing

filled :: ByteString -> ByteString
filled piece = Chars.concat (replicate (largestFile `div` Bytes.length piece) piece)
 where
  largestFile = 4 * 1024 * 1024
