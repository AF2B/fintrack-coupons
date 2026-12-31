module FinTrack.Coupons.ReadingTest (tests) where

import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Bytes
import Data.ByteString.Lazy qualified as LazyBytes
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import FinTrack.Calendar qualified as Calendar
import FinTrack.Coupons.Coupon
import FinTrack.Coupons.Key qualified as Key
import FinTrack.Coupons.Reading (readCoupon)
import FinTrack.Coupons.Sample
import FinTrack.Money qualified as Money
import Hedgehog (Property, annotateShow, assert, forAll, property)
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

tests :: Samples -> TestTree
tests samples =
  testGroup
    "coupon"
    [ testCase "of a page" (reading samples.page @?= purchase 104_000 3_780)
    , testCase "of a document, with its discount" (reading samples.document @?= purchase 4_000 3_610)
    , testGroup
        "in Latin-1"
        [ testCase
            name
            (fmap (.store) (readCoupon Nothing (inLatin1 content)) @?= Just "MERCADO FICTÍCIO LTDA")
        | (name, content) <- [("page", samples.page), ("document", samples.document)]
        ]
    , testCase "the key of the link completes a page without one" $ do
        let page = Text.replace keyText "" samples.page
        reading page @?= Nothing
        fmap (.key) (readCoupon (Just key) (encodeUtf8 page)) @?= Just key
    , testCase "the key of the link wins" $ do
        let page = Text.replace keyText "52060433009911002506550120000007800267301615" samples.page
        fmap (.key) (readCoupon (Just key) (encodeUtf8 page)) @?= Just key
    , testCase "a script may have the name of a document" $
        assertBool
          "it was read"
          (isJust (reading (Text.replace "<script>" "<script>get('infNFe') && 1;" samples.page)))
    , testGroup
        "refused"
        [ testCase name (readCoupon (Just key) (encodeUtf8 content) @?= Nothing)
        | (name, content) <- incomplete samples
        ]
    , testCase "it never repeats who bought" $
        sequence_
          [ assertBool (Text.unpack secret) (not (encodeUtf8 secret `Bytes.isInfixOf` answer content))
          | content <- [samples.page, samples.document]
          , secret <- ["123.456.789-09", "12345678909", "PESSOA"]
          ]
    , testProperty "a file with anything changed gives a complete coupon or none" (damaged samples)
    ]
 where
  answer = LazyBytes.toStrict . encode . reading

reading :: Text -> Maybe Coupon
reading = readCoupon Nothing . encodeUtf8

-- | The purchase of the samples, with what was paid for all and for the coffee.
purchase :: Integer -> Integer -> Maybe Coupon
purchase total coffee = do
  date <- Calendar.parseDate "2026-04-15"
  pure
    Coupon
      { key
      , store = "MERCADO FICTÍCIO LTDA"
      , date
      , total = Money.cents total
      , items =
          [ Item "CAFE TORRADO 500G" "0123" (Quantity 20_000) "UN" (Money.cents 1_890) (Money.cents coffee)
          , Item "BANANA PRATA" "77" (Quantity 5_580) "KG" (Money.cents 700) (Money.cents 390)
          ]
      }

incomplete :: Samples -> [(String, Text)]
incomplete Samples{page, document} =
  [ ("nothing", "")
  ,
    ( "a page that refuses the visit"
    , "<html><title>Request Rejected</title>The requested URL was rejected.</html>"
    )
  , ("no items", Text.replace "\"txtTit\"" "\"x\"" page)
  , ("a day that does not exist", Text.replace "15/04/2026" "31/02/2026" page)
  , ("no store", Text.replace "txtTopo" "x" page)
  , ("no total", Text.replace "txtMax" "x" page)
  , ("a quantity in words", Text.replace "0,558" "meio" page)
  , ("too many units", Text.replace "0,558" "100001" page)
  , ("a long description", Text.replace "BANANA" (Text.replicate 201 "A") page)
  , ("nothing was bought", Text.replace "0,558" "0" page)
  , ("a price in words", Text.replace "18,9<" "caro<" page)
  , ("half of a document", Text.take (Text.length document `div` 2) document)
  , ("a document with a wrong key", Text.replace "NFe35" "NFe36" document)
  , ("a document without a day", Text.replace "2026-04-15T" "T" document)
  , ("a document without a total", Text.replace "40.00" "x" document)
  , ("a document with a negative quantity", Text.replace "0.5580" "-1" document)
  ]

-- | Cuts a piece of a sample and puts something else there.
damaged :: Samples -> Property
damaged samples = property $ do
  content <- forAll (Gen.element [samples.page, samples.document])
  start <- forAll (Gen.integral (Range.linear 0 (Text.length content)))
  size <- forAll (Gen.integral (Range.linear 0 40))
  piece <- forAll (Gen.text (Range.linear 0 20) (Gen.element signs))
  let found = reading (Text.take start content <> piece <> Text.drop (start + size) content)
  annotateShow found
  assert (all isWhole found)
 where
  signs = "<>/\"'= -!.,:0123456789abcdT&;\n" :: [Char]
  isWhole coupon =
    not (Text.null coupon.store)
      && coupon.total > Money.zero
      && not (null coupon.items)
      && Text.length (Key.render coupon.key) == 44
      && all (\item -> item.quantity > Quantity 0 && item.total >= Money.zero) coupon.items

inLatin1 :: Text -> ByteString
inLatin1 = Bytes.pack . Text.unpack
