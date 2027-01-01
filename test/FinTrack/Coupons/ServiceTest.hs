module FinTrack.Coupons.ServiceTest (tests) where

import Data.Aeson (Value (..), object, toJSON, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LazyBytes
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import FinTrack.Coupons.Api (Api, api)
import FinTrack.Coupons.CentralBank (CentralBank (..), MonthlyChange, parseSeries)
import FinTrack.Coupons.Government (Unavailable (..))
import FinTrack.Coupons.Sample
import FinTrack.Coupons.TaxOffice (TaxOffice (..))
import FinTrack.Service.Http (application)
import FinTrack.Service.Testing
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, testCase, (@?=))

tests :: Samples -> TestTree
tests samples =
  testGroup
    "service"
    [ testCase "the link of a coupon gives the purchase" $ asking (Right page) $ \person -> do
        coupon <- jsonOf (post person "/coupons/link" (body link)) :: IO Value
        coupon ./ "access_key" @?= toJSON keyText
        coupon ./ "total_cents" @?= Number 104_000
        coupon ./ "items.1.quantity_e4" @?= Number 5_580
        coupon ./ "items.1.unit_price_cents" @?= Number 700
    , testCase "the file of a coupon gives the purchase" $ asking (Right "") $ \person -> do
        coupon <- jsonOf (sendFile person "POST" "/coupons/file" (LazyBytes.fromStrict page)) :: IO Value
        coupon ./ "store" @?= String "MERCADO FICTÍCIO LTDA"
    , testCase "an office that asks for a captcha is not a wrong link" $
        refusal
          (Right "<html>Digite os caracteres da imagem</html>")
          (`post` "/coupons/link")
          (502, "tax_office_unavailable")
    , testCase "an office that does not answer" $
        refusal (Left (Unavailable "refused")) (`post` "/coupons/link") (502, "tax_office_unavailable")
    , testCase "another link" $ asking (Right page) $ \person -> do
        answer <- codeOf (post person "/coupons/link" (body "https://example.com"))
        answer @?= (422, Just "invalid_coupon_link")
    , testCase "a body without a link" $ asking (Right page) $ \person -> do
        answer <- codeOf (post person "/coupons/link" (object []))
        answer @?= (422, Just "invalid_coupon_link")
    , testCase "a body that is not JSON" $ asking (Right page) $ \person ->
        expect 400 (sendFile person "POST" "/coupons/link" "x")
    , testCase "another file" $ asking (Right "") $ \person -> do
        answer <- codeOf (sendFile person "POST" "/coupons/file" "x")
        answer @?= (422, Just "unreadable_coupon")
    , testCase "a file that is too large" $ asking (Right "") $ \person ->
        expect 413 (sendFile person "POST" "/coupons/file" (LazyBytes.replicate (5 * 1024 * 1024) 120))
    , testCase "the official inflation of each month" $ served (Right "") published $ \person -> do
        series <- jsonOf (get person "/coupons/official-inflation") :: IO Value
        series @?= toJSON [object ["month" .= String "2026-08", "change_bp" .= Number (-32)]]
    , testCase "a central bank that does not answer" $
        served (Right "") (Left (Unavailable "refused")) $ \person -> do
          answer <- codeOf (get person "/coupons/official-inflation")
          answer @?= (502, Just "index_unavailable")
    ]
 where
  page = encodeUtf8 samples.page
  refusal answer send' (status, code) = asking answer $ \person -> do
    refused <- codeOf (send' person (body link))
    refused @?= (status, Just code)

body :: Text -> Value
body address = object ["link" .= address]

-- | Runs a scenario against the service, with an office that always answers the same.
asking :: Either Unavailable ByteString -> (Person -> Assertion) -> Assertion
asking answer = served answer published

published :: Either Unavailable [MonthlyChange]
published = parseSeries "[{\"data\":\"01/08/2026\",\"valor\":\"-0.32\"}]"

-- | Runs a scenario with an office and a central bank that always answer the same.
served
  :: Either Unavailable ByteString
  -> Either Unavailable [MonthlyChange]
  -> (Person -> Assertion)
  -> Assertion
served page inflation scenario = do
  service <- quietService
  newPerson
    ( application
        service
        (Proxy @Api)
        (api TaxOffice{page = const (pure page)} CentralBank{inflation = pure inflation})
    )
    >>= scenario
