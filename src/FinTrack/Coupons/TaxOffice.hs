-- | Visits the public page that the QR code of a coupon opens, in the site of the tax
-- office of each state. It never solves a captcha nor signs in.
module FinTrack.Coupons.TaxOffice
  ( -- * Links
    Link
  , parseLink
  , keyOf

    -- * Visits
  , TaxOffice (..)
  , taxOffice
  )
where

import Control.Monad (guard, (<=<))
import Data.ByteString (ByteString)
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import FinTrack.Coupons.Government (Government (..), Unavailable, isGovernment)
import FinTrack.Coupons.Key (Key)
import FinTrack.Coupons.Key qualified as Key
import Network.HTTP.Client (Request)
import Network.HTTP.Client qualified as Http
import Network.HTTP.Types (parseQueryText, queryTextToQuery)

-- | The address of a coupon, already checked.
data Link = Link
  { request :: Request
  , key :: Key
  }

-- | The access key of the coupon.
keyOf :: Link -> Key
keyOf link = link.key

-- | Reads the address that the QR code of a coupon has. It must be in a site of the
-- government, and have a valid key.
parseLink :: Text -> Maybe Link
parseLink text = do
  guard (not ("@" `Text.isInfixOf` site))
  request <- Http.parseRequest (Text.unpack site)
  guard (isGovernment request)
  key <- listToMaybe (mapMaybe (Key.find <=< snd) query)
  -- Written again because the QR code has a raw "|", which some offices refuse.
  pure Link{request = Http.setQueryString (queryTextToQuery query) request, key}
 where
  (site, parameters) = Text.breakOn "?" (Text.strip text)
  query = parseQueryText (encodeUtf8 parameters)

-- | Who shows the page of a coupon.
newtype TaxOffice = TaxOffice
  { page :: Link -> IO (Either Unavailable ByteString)
  }

-- | The tax offices of every state.
taxOffice :: Government -> TaxOffice
taxOffice government = TaxOffice{page = \link -> government.open link.request}
