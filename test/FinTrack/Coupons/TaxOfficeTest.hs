module FinTrack.Coupons.TaxOfficeTest (tests) where

import Data.ByteString.Char8 qualified as Bytes
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import FinTrack.Coupons.Government (Unavailable (..), isPublic, through)
import FinTrack.Coupons.Key qualified as Key
import FinTrack.Coupons.Sample (key, keyText, link)
import FinTrack.Coupons.TaxOffice
import Network.HTTP.Client (ManagerSettings (..), defaultManagerSettings)
import Network.HTTP.Types (status200, status302, status502)
import Network.Socket (tupleToHostAddress)
import Network.Wai (Application, rawPathInfo, rawQueryString, responseLBS)
import Network.Wai.Handler.Warp (testWithApplication)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "tax office"
    [ testCase "the link of a QR code" (fmap keyOf (parseLink (" " <> link <> " ")) @?= Just key)
    , testCase "the first version of the QR code" $
        assertBool
          "accepted"
          (isJust (parseLink ("http://www.fazenda.pr.gov.br/nfce/qrcode?chNFe=" <> keyText <> "&nVersao=100")))
    , testGroup
        "links that are refused"
        [ testCase name (fmap keyOf (parseLink text) @?= Nothing)
        | (name, text) <- refusedLinks
        ]
    , testCase "the address is written again, since a raw | is refused" $ do
        asked <- newIORef ""
        let office request respond = do
              writeIORef asked (rawQueryString request)
              respond (responseLBS status200 [] "page")
        visiting office (@?= Right "page")
        query <- readIORef asked
        query @?= "?p=" <> encodeUtf8 keyText <> "%7C2%7C1"
    , testCase "it follows the same office" $
        visiting (redirecting "/page") (@?= Right "page")
    , testCase "it does not follow another place" $
        visiting
          (redirecting "http://169.254.169.254/page")
          (@?= Left (Unavailable "it leads to another site"))
    , testCase "an error of the office" $
        visiting (\_ respond -> respond (responseLBS status502 [] "")) (@?= Left (Unavailable "status 502"))
    , testCase "a failure never has the key" $
        visitingAt closedPort $ \case
          Left (Unavailable cause) -> assertBool "no key" (not (Key.render key `Text.isInfixOf` cause))
          Right _ -> assertFailure "it answered"
    , testGroup
        "addresses that are not public"
        [ testCase (show address) (isPublic (tupleToHostAddress address) @?= False)
        | address <-
            [ (127, 0, 0, 1)
            , (10, 0, 0, 1)
            , (172, 16, 0, 1)
            , (192, 168, 0, 1)
            , (169, 254, 169, 254)
            , (0, 0, 0, 0)
            ]
        ]
    , testCase "an address of the internet" (isPublic (tupleToHostAddress (200, 1, 2, 3)) @?= True)
    ]
 where
  closedPort = 1
  refusedLinks =
    [ ("another site", "https://example.com/?p=" <> keyText)
    , ("a similar site", "https://sp.gov.br.example.com/?p=" <> keyText)
    , ("no dot before", "https://evilgov.br/?p=" <> keyText)
    , ("another port", "https://www.nfce.fazenda.sp.gov.br:22/?p=" <> keyText)
    , ("a user", "https://a:b@www.nfce.fazenda.sp.gov.br/?p=" <> keyText)
    , ("another protocol", "file://x.gov.br/etc/passwd?p=" <> keyText)
    , ("a number", "http://169.254.169.254/?p=" <> keyText)
    , ("no key", "https://www.nfce.fazenda.sp.gov.br/qrcode")
    , ("a wrong digit", Text.dropEnd 5 link <> "X")
    , ("not an address", "::")
    , ("only the key", keyText)
    , ("nothing", "")
    , ("the key in the path", "https://x.gov.br/" <> keyText)
    , ("a space in the name", "https://x .gov.br/?p=" <> keyText)
    ]
  redirecting place request respond =
    respond $
      if rawPathInfo request == "/page"
        then responseLBS status200 [] "page"
        else responseLBS status302 [("Location", place)] ""

-- | Visits the link of the samples in a program that takes the place of every office.
visiting :: Application -> (Either Unavailable Bytes.ByteString -> Assertion) -> Assertion
visiting office check = testWithApplication (pure office) (`visitingAt` check)

visitingAt :: Int -> (Either Unavailable Bytes.ByteString -> Assertion) -> Assertion
visitingAt port check = do
  reached <-
    taxOffice
      <$> through
        defaultManagerSettings
          { managerRawConnection = toPort <$> managerRawConnection defaultManagerSettings
          }
  coupon <-
    maybe (assertFailure "the link of the tests") pure (parseLink (Text.replace "https" "http" link))
  reached.page coupon >>= check
 where
  toPort open _ _ _ = open Nothing "127.0.0.1" port
