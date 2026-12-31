# A contributed repository its contributor keeps off their profile and out of their score.
class HiddenContribution < ApplicationRecord
  belongs_to :user
  belongs_to :contributed_repository
end
