import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { t } from "../../lib/apim.js";

const LISTED = { auto: "", yes: true, no: false };

export default class ApimApiSettings extends Component {
  @tracked
  listed =
    { true: "yes", false: "no" }[this.args.model.api.settings.listed] ?? "auto";
  @tracked firstEndpoint = this.args.model.api.settings.first_endpoint ?? null;
  @tracked saving = false;
  @tracked flash = null;

  get choices() {
    const { on_offer } = this.args.model.api.settings;

    return Object.keys(LISTED).map((id) => ({
      id,
      checked: id === this.listed,
      label: t(
        id === "auto"
          ? `reference.settings.auto_${on_offer ? "listed" : "unlisted"}`
          : `reference.settings.listed_${id}`
      ),
    }));
  }

  @action
  chooseListed(id) {
    this.listed = id;
  }

  @action
  chooseFirst(id) {
    this.firstEndpoint = id;
  }

  @action
  async save(event) {
    event?.preventDefault();
    this.saving = true;
    const { api, onUpdate } = this.args.model;

    try {
      onUpdate(
        await ajax("/apim/apis.json", {
          type: "PUT",
          data: {
            api: api.id,
            listed: LISTED[this.listed],
            first_endpoint: this.firstEndpoint ?? "",
          },
        })
      );
      this.args.closeModal();
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      class="apim-api-settings-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @title={{@model.api.name}}
    >
      <:body>
        <form class="apim-page" {{on "submit" this.save}}>
          <fieldset>
            <legend>{{t "reference.settings.who"}}</legend>
            {{#each this.choices as |choice|}}
              <label class="checkbox-label">
                <input
                  checked={{choice.checked}}
                  name="apim-listed"
                  type="radio"
                  {{on "change" (fn this.chooseListed choice.id)}}
                />
                {{choice.label}}
              </label>
            {{/each}}
          </fieldset>
          <div>
            <label for="apim-first-endpoint">
              {{t "reference.settings.first"}}
            </label>
            <DNativeSelect
              id="apim-first-endpoint"
              @nonePlaceholder={{t "reference.settings.first_auto"}}
              @onChange={{this.chooseFirst}}
              @value={{this.firstEndpoint}}
              as |select|
            >
              {{#each @model.api.endpoints as |endpoint|}}
                <select.Option @value={{endpoint.id}}>
                  {{endpoint.http_method}}
                  {{endpoint.url_path}}
                </select.Option>
              {{/each}}
            </DNativeSelect>
            <p class="apim-note">{{t "reference.settings.first_about"}}</p>
          </div>
        </form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.save}}
          @isLoading={{this.saving}}
          @label="discourse_apim.dashboard.plans.save"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
