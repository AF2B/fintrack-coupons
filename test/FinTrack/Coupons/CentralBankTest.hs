module FinTrack.Coupons.CentralBankTest (tests) where

import Data.ByteString (ByteString)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.Maybe (mapMaybe)
import FinTrack.Calendar (parseMonth)
import FinTrack.Coupons.CentralBank
import FinTrack.Coupons.Government (Government (..), Unavailable (..))
import FinTrack.Money (BasisPoints (..))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "central bank"
    [ testCase "the series, as it is published" (parseSeries published @?= Right series)
    , testGroup
        "what is not a series"
        [ testCase (show content) (parseSeries content @?= Left (Unavailable "the series cannot be read"))
        | content <-
            [ ""
            , "[]"
            , "<html>"
            , "[{\"data\":\"15/11/2026\",\"valor\":\"0.36\"}]"
            , "[{\"data\":\"01/13/2026\",\"valor\":\"0.36\"}]"
            , "[{\"data\":\"01/11/2026\",\"valor\":\"0,36\"}]"
            , "[{\"data\":\"01/11/2026\"}]"
            ]
        ]
    , testCase "an answer is remembered, and a failure does not erase it" remembered
    , testCase "a failure is not asked again at once" failing
    ]

published :: ByteString
published =
  "[{\"data\":\"01/08/2026\",\"valor\":\"-0.32\"},{\"data\":\"01/09/2026\",\"valor\":\"0.82\"}]"

series :: [MonthlyChange]
series =
  [ MonthlyChange{month, change = BasisPoints change}
  | (month, change) <- zip (mapMaybe parseMonth ["2026-08", "2026-09"]) [-32, 82]
  ]

remembered :: Assertion
remembered = do
  clock <- newIORef 0
  visits <- newIORef (0 :: Int)
  answer <- newIORef (Right published)
  bank <-
    centralBank
      (readIORef clock)
      Government{open = const (modifyIORef' visits (+ 1) *> readIORef answer)}
  bank.inflation >>= (@?= Right series)
  bank.inflation >>= (@?= Right series)
  readIORef visits >>= (@?= 1)
  writeIORef answer (Left (Unavailable "status 502"))
  writeIORef clock aDay
  bank.inflation >>= (@?= Right series)
  readIORef visits >>= (@?= 2)
 where
  aDay = 24 * 60 * 60

failing :: Assertion
failing = do
  clock <- newIORef 0
  answer <- newIORef (Left (Unavailable "status 502"))
  bank <- centralBank (readIORef clock) Government{open = const (readIORef answer)}
  bank.inflation >>= (@?= Left (Unavailable "status 502"))
  writeIORef answer (Right published)
  bank.inflation >>= (@?= Left (Unavailable "status 502"))
  writeIORef clock 61
  bank.inflation >>= (@?= Right series)
