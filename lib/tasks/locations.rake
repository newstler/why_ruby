# frozen_string_literal: true

namespace :locations do
  desc "Re-normalize all user locations via geocoding"
  task refresh: :environment do
    User.refresh_locations!
    Rails.cache.delete(User::MAP_CACHE_KEY)
    puts "Done! #{User.where.not(latitude: nil).count} users have coordinates. Map cache cleared."
  end
end
