class MergedPullRequest < ApplicationRecord
  belongs_to :user
  belongs_to :contributed_repository
end
