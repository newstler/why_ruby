# A public repository somebody else owns, in which one of our users has merged pull requests.
class ContributedRepository < ApplicationRecord
  has_many :merged_pull_requests, dependent: :delete_all
  has_many :hidden_contributions, dependent: :delete_all
  has_many :star_snapshots, class_name: "RepositoryStarSnapshot", dependent: :delete_all

  # Repositories that earn points. Archived ones count: the merged work was real.
  scope :countable, -> { where(language: "Ruby", fork: false, available: true, stars: 1..) }

  # What the nightly update re-reads: Ruby and new repositories every night, and the
  # rest, which cannot score unless their language changes, once a week.
  scope :due_for_refresh, lambda {
    where(language: "Ruby").or(where(refreshed_at: nil)).or(where(refreshed_at: ...6.days.ago))
  }

  def url = "https://github.com/#{name_with_owner}"

  def owner_login = name_with_owner.split("/").first

  # The share of the repository's stars that +count+ merged pull requests earn.
  def points_for(count)
    return 0.0 if merged_prs_count.zero?

    stars * [ count.fdiv(merged_prs_count), 1.0 ].min
  end
end
