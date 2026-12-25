import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { t } from "../../lib/apim.js";

// Asks someone which organisation they're from, and what they'll use a key for
export default class ApimAboutForm extends Component {
  @service siteSettings;

  draft = {
    organisation: this.args.organisation ?? "",
    purpose: this.args.purpose ?? "",
  };

  get required() {
    return this.siteSettings.discourse_apim_ask_purpose ? "required:trim|" : "";
  }

  @action
  async save({ organisation, purpose }) {
    try {
      await this.args.onSave({ organisation, purpose });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <Form
      class="apim-about-form"
      id={{@id}}
      @data={{this.draft}}
      @onSubmit={{this.save}}
      as |form|
    >
      <form.Field
        @description={{t "about.organisation_note"}}
        @format="full"
        @name="organisation"
        @title={{t "about.organisation"}}
        @type="input"
        @validation="{{this.required}}length:0,200"
        as |field|
      >
        <field.Control autocomplete="organization" />
      </form.Field>
      <form.Field
        @description={{t "about.purpose_note"}}
        @format="full"
        @name="purpose"
        @title={{t "about.purpose"}}
        @type="textarea"
        @validation="{{this.required}}length:0,2000"
        as |field|
      >
        <field.Control @height={{90}} />
      </form.Field>
      <form.Actions>
        <form.Submit @label={{@buttonLabel}} />
        <form.Button class="btn-flat" @action={{@onCancel}} @label="cancel" />
      </form.Actions>
    </Form>
  </template>
}
