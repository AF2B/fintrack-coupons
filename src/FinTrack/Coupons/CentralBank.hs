-- | The official inflation, which the central bank publishes. The visit carries nothing about
-- who asks: it is the same one for everybody.
module FinTrack.Coupons.CentralBank
  ( CentralBank (..)
  , MonthlyChange (..)
  , Seconds
  , centralBank
  , parseSeries
  )
where

import Control.Concurrent.MVar (modifyMVar, newMVar)
import Control.Monad ((<=<))
import Data.Aeson (FromJSON (..), ToJSON (..), eitherDecodeStrict, object, withObject, (.:), (.=))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Calendar (Month)
import FinTrack.Calendar qualified as Calendar
import FinTrack.Coupons.Government (Government (..), Unavailable (..))
import FinTrack.Decimal qualified as Decimal
import FinTrack.Money (BasisPoints (..))
import FinTrack.Money qualified as Money
import Network.HTTP.Client qualified as Http

-- | Who publishes the official inflation.
newtype CentralBank = CentralBank
  { inflation :: IO (Either Unavailable [MonthlyChange])
  -- ^ the last months, from the oldest to the newest
  }

-- | How much prices changed in a month.
data MonthlyChange = MonthlyChange
  { month :: Month
  , change :: BasisPoints
  }
  deriving stock (Eq, Show)

-- | The time of a clock that never goes back.
type Seconds = Double

-- | What the last visit gave, and until when it is enough.
data Known = Known
  { enoughUntil :: Seconds
  , series :: Either Unavailable [MonthlyChange]
  }

-- | Asks the central bank and remembers the answer, which changes once a month. While it does
-- not answer, the last known series is still the right one for its months.
centralBank
  :: IO Seconds
  -- ^ the clock
  -> Government
  -> IO CentralBank
centralBank clock government = do
  memory <- newMVar Nothing
  pure CentralBank{inflation = modifyMVar memory remembered}
 where
  remembered memory = do
    now <- clock
    case memory of
      Just known | now < known.enoughUntil -> pure (memory, known.series)
      _ -> do
        answer <- visit government
        let known = renewed now memory answer
        pure (Just known, known.series)

renewed :: Seconds -> Maybe Known -> Either Unavailable [MonthlyChange] -> Known
renewed now memory answer = case (answer, memory) of
  (Right _, _) -> Known{enoughUntil = now + freshSeconds, series = answer}
  (Left _, Just Known{series = Right old}) -> retried (Right old)
  (Left _, _) -> retried answer
 where
  retried series = Known{enoughUntil = now + retrySeconds, series}
  freshSeconds = 6 * 60 * 60
  -- Who asks in the meantime does not wait for a site that is down.
  retrySeconds = 60

visit :: Government -> IO (Either Unavailable [MonthlyChange])
visit government = case Http.parseRequest address of
  Nothing -> pure (Left (Unavailable "its address is not valid"))
  Just request -> (parseSeries =<<) <$> government.open request
 where
  -- Series 433 is the IPCA: the change of each month, in percent.
  address =
    "https://api.bcb.gov.br/dados/serie/bcdata.sgs.433/dados/ultimos/"
      <> show publishedMonths
      <> "?formato=json"

-- | Prices are compared for a year, and the index of a month comes out in the next one.
publishedMonths :: Int
publishedMonths = 15

-- | Reads the series as the central bank writes it.
parseSeries :: ByteString -> Either Unavailable [MonthlyChange]
parseSeries = nonEmpty <=< first (const unreadable) . fmap (map (.published)) . eitherDecodeStrict @[Published]
 where
  nonEmpty series = if null series then Left unreadable else Right series
  unreadable = Unavailable "the series cannot be read"

-- | A month of the series, in the form of the central bank.
newtype Published = Published {published :: MonthlyChange}

instance FromJSON Published where
  parseJSON = withObject "Published" $ \fields -> do
    day <- fields .: "data"
    percent <- fields .: "valor"
    maybe (fail "not a month of the series") (pure . Published) $
      MonthlyChange <$> parseFirstDay day <*> parsePercent percent

-- | Reads a month from its first day, such as @01/11/2026@.
parseFirstDay :: Text -> Maybe Month
parseFirstDay text = case Text.splitOn "/" text of
  ["01", month, year] -> Calendar.parseMonth (year <> "-" <> month)
  _ -> Nothing

parsePercent :: Text -> Maybe BasisPoints
parsePercent = fmap (BasisPoints . Money.roundHalfAway . (* pointsPerPercent) . toRational) . Decimal.parse
 where
  pointsPerPercent = 100

instance ToJSON MonthlyChange where
  toJSON one = object ["month" .= one.month, "change_bp" .= one.change]
