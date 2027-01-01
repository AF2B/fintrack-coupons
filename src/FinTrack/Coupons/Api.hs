-- | The routes of the service and what answers each one. The log never has the link nor
-- the content: both tell what a person bought.
module FinTrack.Coupons.Api
  ( Api
  , api
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), (.=))
import Data.ByteString (ByteString)
import Data.Text (Text)
import FinTrack.Coupons.CentralBank (CentralBank (..), MonthlyChange)
import FinTrack.Coupons.Coupon (Coupon)
import FinTrack.Coupons.Government (Unavailable (..))
import FinTrack.Coupons.Reading (readCoupon)
import FinTrack.Coupons.TaxOffice (TaxOffice (..))
import FinTrack.Coupons.TaxOffice qualified as TaxOffice
import FinTrack.Service.Fields (record, withDefault)
import FinTrack.Service.Http (Health, health)
import FinTrack.Service.Http.Action (Action)
import FinTrack.Service.Http.Action qualified as Action
import FinTrack.Service.Http.Combinators (FileBody, JsonBody, Owned)
import FinTrack.Service.Log qualified as Log
import FinTrack.Service.Problem (Problem (..))
import Servant.API
import Servant.Server (ServerT)

-- | Everything that the service answers.
type Api =
  Health
    :<|> Owned
      :> "coupons"
      :> ( "link" :> JsonBody 1 CouponLink :> Post '[JSON] Coupon
             :<|> "file" :> FileBody 2 :> Post '[JSON] Coupon
             :<|> "official-inflation" :> Get '[JSON] [MonthlyChange]
         )

-- | The address that a QR code has.
newtype CouponLink = CouponLink Text

instance FromJSON CouponLink where
  parseJSON = record "link" (CouponLink <$> withDefault "link" "")

-- | Answers every route.
api :: TaxOffice -> CentralBank -> ServerT Api Action
api office bank = health Nothing :<|> \_ -> fromLink office :<|> fromFile :<|> officialInflation bank

fromLink :: TaxOffice -> CouponLink -> Action Coupon
fromLink office (CouponLink text) = do
  link <- TaxOffice.parseLink text `Action.orElse` invalidLink
  liftIO (office.page link) >>= \case
    Left (Unavailable cause) -> hidden cause
    -- The page may ask for a captcha or for a login: a person has to open it.
    Right page -> maybe (hidden "the page has no coupon") pure (readCoupon (Just (TaxOffice.keyOf link)) page)

hidden :: Text -> Action a
hidden cause = do
  Action.logged
    (\logger -> Log.warning logger "coupon not found in the tax office" ["error" .= cause])
  Action.refuse officeUnavailable

-- | Reads a page that a person saved, or the XML of the purchase.
fromFile :: ByteString -> Action Coupon
fromFile content = readCoupon Nothing content `Action.orElse` unreadable

officialInflation :: CentralBank -> Action [MonthlyChange]
officialInflation bank =
  liftIO bank.inflation >>= \case
    Right series -> pure series
    Left (Unavailable cause) -> do
      Action.logged
        (\logger -> Log.warning logger "central bank did not answer" ["error" .= cause])
      Action.refuse indexUnavailable

invalidLink, unreadable, officeUnavailable, indexUnavailable :: Problem
invalidLink = Problem 422 "invalid_coupon_link" "The link is not the one of a coupon"
unreadable = Problem 422 "unreadable_coupon" "The content is not a complete coupon"
officeUnavailable = Problem 502 "tax_office_unavailable" "The tax office does not show the coupon"
indexUnavailable = Problem 502 "index_unavailable" "The central bank does not answer"
