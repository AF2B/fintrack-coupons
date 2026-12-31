module FinTrack.Coupons.KeyTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Coupons.Key qualified as Key
import FinTrack.Coupons.Sample (keyText, withDigit)
import Hedgehog (Property, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "access key"
    [ testGroup
        "accepted"
        [ testCase name (fmap Key.render (Key.parse text) @?= Just (Text.filter (/= ' ') text))
        | (name, text) <- accepted
        ]
    , testGroup "refused" [testCase name (Key.parse text @?= Nothing) | (name, text) <- refused]
    , testCase "it is found right after another number" $
        Key.find ("Protocolo 10042 2026 " <> keyText) @?= Key.parse keyText
    , testCase "a page that is only digits ends" $
        Key.find (Text.replicate 1_000_000 "1") @?= Nothing
    , testProperty "a wrong digit is always noticed" anotherDigit
    , testProperty "it is found in groups, whatever is around" foundInGroups
    ]
 where
  accepted =
    [ ("the example of the manual", manual)
    , ("in groups of four", "5206 0433 0099 1100 2506 5501 2000 0007 8002 6730 1615")
    , ("with letters in the company", Key.render (withDigit ("352607AB12CD34EF56" <> Text.drop 18 body)))
    ]
  refused =
    [ ("nothing", "")
    , ("no check digit", body)
    , ("only letters", Text.replicate 44 "A")
    , ("not ASCII", Text.replicate 44 "é")
    , ("digits of another alphabet", Text.replicate 44 "٣")
    ]
  body = Text.dropEnd 1 keyText

manual :: Text
manual = "52060433009911002506550120000007800267301615"

-- | The remainders 0 and 1 have the same check digit, so a few changes are not noticed.
-- In the example of the manual, none of them is possible.
anotherDigit :: Property
anotherDigit = property $ do
  digit <- forAll Gen.digit
  let changed = Text.dropEnd 1 manual <> Text.singleton digit
  fmap Key.render (Key.parse changed) === (if changed == manual then Just manual else Nothing)

foundInGroups :: Property
foundInGroups = property $ do
  body <- forAll (Gen.text (Range.singleton 43) Gen.digit)
  before <- forAll (Gen.text (Range.linear 0 30) (Gen.element ['a' .. 'z']))
  let key = withDigit body
  Key.find (before <> " " <> Text.unwords (Text.chunksOf 4 (Key.render key)) <> " fim") === Just key
