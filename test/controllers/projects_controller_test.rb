require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @fan = users(:user_with_testimonial)
    @admin = users(:admin_user)
    @popular = contributed_repositories(:popular_gem)
    MergedPullRequest.create!(user: @fan, contributed_repository: @popular, number: 1, merged_at: 1.day.ago)
    @fan.update_columns(normalized_location: "Berlin, DE", latitude: 52.5, longitude: 13.4)
    @admin.update_columns(normalized_location: "Hamburg, DE", latitude: 53.5, longitude: 10.0)
  end

  def titles(within: "#projects-grid-mobile")
    css_select("#{within} h3 a").map { |a| a.text.squish }
  end

  test "lists personal and contributed projects with the people behind them" do
    get community_projects_path

    assert_response :success
    assert_equal [ "admin_test/admin-tool", "rubyist1/awesome-rails-gem", "bigorg/popular-gem" ], titles
    assert_select "#projects-grid-mobile a[href=?]", user_path(@fan)
    assert_select "h1", /projects/
  end

  test "sorts by today's trend unless asked otherwise" do
    get community_projects_path

    assert_select "[data-award=trending][aria-current=true] a", "Trending today"
  end

  test "has no missing translations" do
    get community_projects_path(location: "Berlin, DE")

    assert_no_match(/translation[ _]missing/i, response.body)
    assert_select "ul[aria-label=?]", I18n.t("projects.card.members")
  end

  test "keeps the list inside the same block as the sticky header" do
    get community_projects_path
    assert_select ".space-y-8 #projects-grid-mobile"

    get users_path
    assert_select ".space-y-8 #users-grid-mobile"
  end

  test "switches between users and projects, keeping filters and dropping the sort" do
    get users_path(location: "DE", sort: "new")
    assert_select "a[data-turbo-frame=_top][href=?]", community_projects_path(location: "DE"), text: "Show Projects"

    get community_projects_path(location: "DE", sort: "recent")
    assert_select "a[data-turbo-frame=_top][href=?]", users_path(location: "DE"), text: "Show Developers"
  end

  test "offers the switch to signed-in people too" do
    sign_in @fan

    get users_path
    assert_select "a", text: "Show Projects"

    get community_projects_path
    assert_select "a", text: "Show Developers"
  end

  test "lists the projects of the people in the filtered map area" do
    get community_projects_path(south: 52, north: 53, west: 13, east: 14)

    assert_equal [ "rubyist1/awesome-rails-gem", "bigorg/popular-gem" ], titles
  end

  test "lists the rest of the country after a city, without repeating" do
    get community_projects_path(location: "Berlin, DE")

    assert_equal [ "rubyist1/awesome-rails-gem", "bigorg/popular-gem" ], titles
    assert_equal [ "admin_test/admin-tool" ], titles(within: "#other-projects-grid-mobile")
  end

  test "has no open to work filter, and ignores one carried over from the people view" do
    @admin.update_columns(open_to_work: true)

    get community_projects_path(open_to_work: "1")

    assert_select "a", text: /Open to work/, count: 0
    assert_equal 3, titles.size

    get users_path(open_to_work: "1")
    assert_select "a", text: /Open to work/
    assert_select "a[href=?]", community_projects_path, text: "Show Projects"
  end

  test "sorts by recent activity" do
    MergedPullRequest.update_all(merged_at: 1.minute.ago)

    get community_projects_path(sort: "recent")

    assert_equal "bigorg/popular-gem", titles.first
  end

  test "appends the next page as a turbo stream" do
    25.times { |i| @fan.projects.create!(name: "p#{i}", github_url: "https://github.com/rubyist1/p#{i}") }

    get community_projects_path
    assert_select "#infinite-scroll-pagination a[rel=next][href=?]", community_projects_path(page: 2, sort: "trending")

    get community_projects_path(page: 2), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[target=projects-grid-mobile] h3", 8
  end

  test "survives junk parameters" do
    get community_projects_path(sort: "junk", dir: "junk", page: "junk", other_page: "-1", location: "Nowhere, ZZ")

    assert_response :success
  end

  test "draws a star chart only where there is history" do
    get community_projects_path

    # admin-tool and awesome-rails-gem have records, popular-gem has none.
    assert_select "#projects-grid-mobile [data-controller=heatmap]", 2
  end

  test "lists a map area that crosses the date line" do
    @fan.update_columns(latitude: -17.0, longitude: 179.5)

    get community_projects_path(south: -20, north: -10, west: 170, east: -170)

    assert_equal [ "rubyist1/awesome-rails-gem", "bigorg/popular-gem" ], titles
  end

  test "keeps the rest of the country back until the city's list is complete, then pages it" do
    25.times do |i|
      @fan.projects.create!(name: "berlin#{i}", github_url: "https://github.com/rubyist1/berlin#{i}")
      @admin.projects.create!(name: "hamburg#{i}", github_url: "https://github.com/admin_test/hamburg#{i}")
    end

    get community_projects_path(location: "Berlin, DE")
    assert_select "#other-country-section-placeholder"
    assert_select "#other-country-section", 0

    get community_projects_path(location: "Berlin, DE", page: 2), as: :turbo_stream
    assert_select "turbo-stream[target=other-country-section-placeholder] #other-projects-grid-mobile h3", 20

    get community_projects_path(location: "Berlin, DE", other_page: 2), as: :turbo_stream
    assert_select "turbo-stream[target=other-projects-grid-mobile] h3", 6
  end

  test "lives at the root of the community domain" do
    host! Rails.application.config.x.domains.community

    get "/projects"

    assert_response :success
    assert_select "h1", /projects/
  end

  test "people keep the open to work filter on later pages" do
    45.times { |i| User.create!(github_id: 700_000 + i, username: "seeker#{i}", open_to_work: true) }

    get users_path(open_to_work: "1", page: 2), as: :turbo_stream

    assert_select "a[rel=next][href*=?]", "open_to_work=1"
  end

  test "escapes the company typed into the address, and still links handles" do
    attack = "<img src=x onerror=alert(1)> @rails"

    [ users_path(company: attack), community_projects_path(company: attack) ].each do |path|
      get path

      assert_select "img[onerror]", 0
      assert_select "p a[href=?]", "https://github.com/rails", text: "@rails"
    end
  end

  test "a further page does not work out the award leaders it never shows" do
    lookups = []
    record = ->(*, payload) { lookups << payload[:sql] if payload[:sql].include?("LIMIT 1 OFFSET 0") }

    ActiveSupport::Notifications.subscribed(record, "sql.active_record") do
      get community_projects_path(page: 2), as: :turbo_stream
    end

    assert_response :success
    assert_empty lookups
  end

end
