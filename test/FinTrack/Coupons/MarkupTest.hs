module FinTrack.Coupons.MarkupTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Coupons.Markup
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "markup"
    [ testCase "an element inside another with the same name" $
        listed "<b class='x'>a<b>c</b>d</b>e" @?= ["a c d"]
    , testCase "an element inside a chosen one is listed too" $
        listed "<b class='x'>a<i id='x'>c</i></b>" @?= ["a c", "c"]
    , testCase "the names in capital letters" $
        listed "<SPAN CLASS=\"y x\">a</span>b" @?= ["a"]
    , testCase "scripts, styles and comments are not seen" $
        seen "a<script>if (1<b) \"</b>\"</SCRIPT>b<!-- <b>c</b> -->d<style>e</style >f" @?= "a b d f"
    , testCase "a script without an end hides the rest" $
        seen "a<script>b" @?= "a"
    , testCase "characters written by name and by number" $
        seen "Caf&eacute;&nbsp;&#65;&amp;B" @?= "Café A&B"
    , testCase "control characters" $
        seen "a\x0\&b\x85\&c\td" @?= "a b c d"
    , testCase "a long text inside many elements is not kept" $
        listed (Text.replicate 60 "<b class='x'>" <> Text.replicate 1_000_000 "a") @?= replicate 60 ""
    , testCase "elements that are never closed" $
        length (listed (Text.replicate 20_000 "<b class='x'>a")) @?= 20_000
    , testCase "elements of an XML" $
        map visibleText (inside "b" (parseXml "<a><b>1</b><c>2</c><b>3</b></a>")) @?= ["1", "3"]
    ]
 where
  seen = visibleText . parsePage

listed :: Text -> [Text]
listed = map snd . elementsOf (\names -> if "x" `elem` names then Just () else Nothing) . parsePage
