import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { t } from "../../lib/apim.js";

const LISTED = { auto: "", yes: true, no: false };

export default class ApimApiSettings extends Component {
  @tracked saving = false;
  @tracked flash = null;
  @tracked form = null;

  draft = {
    listed:
      { true: "yes", false: "no" }[this.args.model.api.settings.listed] ??
      "auto",
    first_endpoint: this.args.model.api.settings.first_endpoint ?? null,
  };

  get choices() {
    const { on_offer } = this.args.model.api.settings;

    return Object.keys(LISTED).map((id) => ({
      id,
      label: t(
        id === "auto"
          ? `reference.settings.auto_${on_offer ? "listed" : "unlisted"}`
          : `reference.settings.listed_${id}`
      ),
    }));
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async save({ listed, first_endpoint }) {
    this.saving = true;
    const { api, onUpdate } = this.args.model;

    try {
      onUpdate(
        await ajax("/apim/apis.json", {
          type: "PUT",
          data: {
            api: api.id,
            listed: LISTED[listed],
            first_endpoint: first_endpoint ?? "",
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
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.save}}
          as |form|
        >
          <form.Field
            @format="full"
            @name="listed"
            @showTitle={{false}}
            @title={{t "reference.settings.who"}}
            @type="radio-group"
            @validation="required"
            as |field|
          >
            <field.Control @title={{t "reference.settings.who"}} as |group|>
              {{#each this.choices key="id" as |choice|}}
                <group.Radio @value={{choice.id}}>{{choice.label}}</group.Radio>
              {{/each}}
            </field.Control>
          </form.Field>
          <form.Field
            @description={{t "reference.settings.first_about"}}
            @format="full"
            @name="first_endpoint"
            @showOptional={{false}}
            @title={{t "reference.settings.first"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <DNativeSelect
                aria-describedby={{field.describedBy}}
                id={{field.id}}
                @nonePlaceholder={{t "reference.settings.first_auto"}}
                @onChange={{field.set}}
                @value={{field.value}}
                as |select|
              >
                {{#each @model.api.endpoints as |endpoint|}}
                  <select.Option @value={{endpoint.id}}>
                    {{endpoint.http_method}}
                    {{endpoint.url_path}}
                  </select.Option>
                {{/each}}
              </DNativeSelect>
            </field.Control>
          </form.Field>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.form.submit}}
          @isLoading={{this.saving}}
          @label="discourse_apim.dashboard.plans.save"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
