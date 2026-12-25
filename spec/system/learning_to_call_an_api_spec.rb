# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Learning to call an API" do
  fab!(:jane) { Fabricate(:user, username: "jane", refresh_auto_groups: true) }
  fab!(:admin)

  let(:azure) { FakeAzure.new }
  let(:reference) { PageObjects::Pages::ApimReference.new }
  let(:example) { PageObjects::Components::ApimRequest.new }
  let(:keys_page) { PageObjects::Pages::ApimKeys.new }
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

  def allow_trying(id)
    DiscourseApim::Operation.find_by!(azure_id: id).update!(try_it: true)
  end

  it "takes someone from no key to their first call" do
    allow_trying("areas")
    stub_request(:get, "https://example.azure-api.net/growth/v1/areas/M1%201AE").to_return(
      body: { score: 7 }.to_json,
    )
    sign_in(jane)

    keys_page.visit_for(jane)
    keys_page.get_key("free", organisation: "Northshire Hospital", purpose: "Charts")
    expect(keys_page).to have_steps_done(count: 1)
    expect(example).to have_code("Subscription-Key: YOUR_KEY")
    azure_id = "free-#{azure.users.keys.sole}"
    example.show_key
    expect(example).to have_code("Subscription-Key: #{azure.secret(azure_id)}")

    example.start_trying.fill_in_parameter("postcode", "M1 1AE")
    expect(example).to have_code("/areas/M1%201AE")
    example.send_call
    expect(example).to have_focused_result('"score": 7')
    expect(keys_page).to have_steps_done(count: 2)

    azure.record(azure_id, 1.minute.ago, success: 1)
    sync
    expect(keys_page).to have_steps_done(count: 3)
    expect(keys_page).to have_figure("1")
  end

  it "can be read, filtered and asked about" do
    SiteSetting.discourse_apim_questions_category = Fabricate(:category, name: "Questions").id
    sign_in(jane)

    # There's only one API, so there's no need to choose
    reference.open_from_sidebar
    expect(reference).to have_heading("Growth API")
    example.choose_language("Python")
    expect(example).to have_code("requests.get(")

    reference.open_endpoint("/calculate")
    expect(reference).to have_heading("Calculate")
    expect(reference).to have_description_of("height")
    expect(example).to have_code("requests.post(")
    expect(example).to have_no_way_to_try

    reference.ask_a_question
    expect(composer).to have_value("About `POST /calculate`:\n\n")
    expect(composer.category_chooser).to have_selected_name("Questions")
  end

  it "lets an admin give a better example, and let people send it" do
    sign_in(admin)
    reference.visit_endpoint("growth", "calculate")
    expect(example).to have_made_up_values

    example.start_trying.fill_in_body('{"height": ')
    expect(example).to have_no_way_to_save
    example.fill_in_body('{"height": 80}').save_example
    expect(example).to have_no_made_up_values
    example.let_people_send_it

    sign_in(jane)
    reference.visit_endpoint("growth", "calculate")
    expect(example).to have_code('"height": 80')
    # Once they have a key
    expect(example).to have_link_to_get_key
  end
end
