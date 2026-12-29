# A public repository somebody else owns, in which one of our users has merged pull requests.
class ContributedRepository < ApplicationRecord
  has_many :merged_pull_requests, dependent: :delete_all

  # Repositories that earn points. Archived ones count: the merged work was real.
  scope :countable, -> { where(language: "Ruby", fork: false, available: true, stars: 1..) }

  def url = "https://github.com/#{name_with_owner}"

  def owner_login = name_with_owner.split("/").first

  # The share of the repository's stars that +count+ merged pull requests earn.
  def points_for(count)
    return 0.0 if merged_prs_count.zero?

    stars * [ count.fdiv(merged_prs_count), 1.0 ].min
  end
end
