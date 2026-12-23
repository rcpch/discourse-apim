# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "API reference" do
  fab!(:jane) { Fabricate(:user, username: "jane", refresh_auto_groups: true) }
  fab!(:admin)

  let(:azure) { FakeAzure.new }
  let(:composer) { PageObjects::Components::Composer.new }

  before do
    set_up_apim
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
    azure.add_endpoint(
      "growth",
      "post",
      "/calculate",
      id: "calculate",
      summary: "Calculate",
      requestBody: {
        content: {
          "application/json" => {
            schema: {
              type: "object",
              properties: {
                height: {
                  type: "number",
                },
              },
            },
          },
        },
      },
    )
    azure.add_endpoint(
      "growth",
      "get",
      "/areas/{postcode}",
      id: "areas",
      parameters: [{ name: "postcode", in: "path", required: true, example: "SW1A 1AA" }],
    )
    DiscourseApim::Sync.new.catalogue
    sync
  end

  it "can be read, filtered and asked about" do
    SiteSetting.discourse_apim_questions_category = Fabricate(:category, name: "Questions").id
    sign_in(jane)

    visit("/")
    find(".sidebar-section-link[data-link-name='apim-reference']").click
    # There's only one API, so there's no need to choose
    expect(page).to have_css("h1", text: "Growth API")
    find(".apim-request [role='tab']", text: "Python").click
    expect(page).to have_css(".apim-request pre", text: "requests.get(")

    find(".apim-endpoints a", text: "/calculate").click
    expect(page).to have_css("h1", text: "Calculate")
    expect(page).to have_css(".apim-request pre", text: "requests.post(")
    expect(page).to have_no_css(".apim-request__try")
    expect(page).to have_css(".apim-fields", text: "height")

    find(".apim-reference .btn", text: I18n.t("js.discourse_apim.reference.ask")).click
    expect(composer).to have_value("About `POST /calculate`:\n\n")
    expect(page).to have_css(".category-chooser", text: "Questions")
  end

  it "lets an admin give a better example, and let people send it" do
    sign_in(admin)

    visit("/apim/reference/growth/calculate")
    expect(page).to have_content(I18n.t("js.discourse_apim.request.made_up"))
    find(".apim-request__try").click
    find(".apim-request__body").fill_in(with: '{"height": ')
    expect(page).to have_css(".apim-request__save[disabled]")
    find(".apim-request__body").fill_in(with: '{"height": 80}')
    find(".apim-request__save").click
    expect(page).to have_no_content(I18n.t("js.discourse_apim.request.made_up"))
    check(I18n.t("js.discourse_apim.request.allow_trying"))

    operation = DiscourseApim::Operation.find_by!(azure_id: "calculate")
    try_until_success { expect(operation.reload.try_it).to eq(true) }
    expect(operation.custom_example["body"]).to eq("height" => 80)
  end
end
