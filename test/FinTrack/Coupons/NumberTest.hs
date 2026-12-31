module FinTrack.Coupons.NumberTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Coupons.Number qualified as Number
import FinTrack.Money qualified as Money
import Hedgehog (Property, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "numbers"
    [ testGroup
        "what is beyond the cent is rounded"
        [ testCase (Text.unpack text) (Number.cents text @?= Money.cents <$> amount)
        | (text, amount) <- amounts
        ]
    , testGroup
        "a page writes them in another way"
        [ testCase (Text.unpack text) (Number.fromPage text @?= plain)
        | (text, plain) <- pages
        ]
    , testProperty "an amount is read back from a page and from a document" readBack
    ]
 where
  amounts =
    [ ("0", Just 0)
    , ("12", Just 1_200)
    , ("12.3", Just 1_230)
    , ("5.894", Just 589)
    , ("5.895", Just 590)
    , ("0.999", Just 100)
    , ("", Nothing)
    , (".", Nothing)
    , ("1,5", Nothing)
    , ("-1", Nothing)
    , ("1e3", Nothing)
    , ("1.2.3", Nothing)
    ]
  pages =
    [ ("2", "2")
    , ("0,558", "0.558")
    , ("1.0000", "1.0000")
    , ("2.5", "2.5")
    , ("1.234", "1234")
    , ("1.234,5", "1234.5")
    , ("1.234.567,89", "1234567.89")
    , ("1234,5", "1234.5")
    ]

readBack :: Property
readBack = property $ do
  whole <- forAll (Gen.integral (Range.exponential 0 99_999_999))
  decimals <- forAll (Gen.text (Range.singleton 2) Gen.digit)
  let expected = Just (Money.cents (whole * 100 + read' decimals))
  Number.cents (Text.show whole <> "." <> decimals) === expected
  Number.cents (Number.fromPage (grouped whole <> "," <> decimals)) === expected
 where
  read' = Text.foldl' (\number digit -> number * 10 + toInteger (fromEnum digit - fromEnum '0')) 0

grouped :: Integer -> Text
grouped = Text.reverse . Text.intercalate "." . Text.chunksOf 3 . Text.reverse . Text.show
