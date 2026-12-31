-- | Reads the fiscal coupon of a purchase: the store, the day and every item. It keeps
-- nothing, and never returns who bought it.
module FinTrack.Coupons
  ( program
  )
where

import Data.Proxy (Proxy (..))
import Data.Text (Text)
import FinTrack.Coupons.Api (Api, api)
import FinTrack.Coupons.TaxOffice qualified as TaxOffice
import FinTrack.Service (Common, commonSettings, start)
import FinTrack.Service.Http (application)
import FinTrack.Service.Program (Program (..), serve)
import FinTrack.Service.Settings (Settings)
import FinTrack.Service.Settings qualified as Settings

-- | The service as a program.
program
  :: Text
  -- ^ the version
  -> Program
program version =
  Program
    { name = "coupons"
    , summary = "Fiscal coupons"
    , commands = [serve (answerRequests version)]
    }

settings :: Settings Common
settings = commonSettings ":8084" "127.0.0.1:9094"

answerRequests :: Text -> IO ()
answerRequests version = do
  common <- Settings.load settings
  office <- TaxOffice.connect
  start version timeLimit common $ \service -> pure (application service (Proxy @Api) (api office))
 where
  -- More than a visit to a tax office may take.
  timeLimit = 25
