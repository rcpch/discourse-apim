import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { t } from "../../lib/apim.js";

// Asks someone which organisation they're from, and what they'll use a key for
export default class ApimAboutForm extends Component {
  @service siteSettings;

  @tracked organisation = this.args.organisation ?? "";
  @tracked purpose = this.args.purpose ?? "";
  @tracked saving = false;

  get purposeId() {
    return `${this.args.id}-purpose`;
  }

  get organisationNoteId() {
    return `${this.args.id}-note`;
  }

  get purposeNoteId() {
    return `${this.purposeId}-note`;
  }

  @action
  typeOrganisation(event) {
    this.organisation = event.target.value;
  }

  @action
  typePurpose(event) {
    this.purpose = event.target.value;
  }

  @action
  async save(event) {
    event.preventDefault();
    this.saving = true;

    try {
      const { organisation, purpose } = this;
      await this.args.onSave({ organisation, purpose });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <form class="apim-form" {{on "submit" this.save}}>
      <div>
        <label for={{@id}}>{{t "about.organisation"}}</label>
        <input
          aria-describedby={{this.organisationNoteId}}
          autocomplete="organization"
          id={{@id}}
          maxlength="200"
          required={{this.siteSettings.discourse_apim_ask_purpose}}
          type="text"
          value={{this.organisation}}
          {{on "input" this.typeOrganisation}}
        />
        <p class="apim-note" id={{this.organisationNoteId}}>
          {{t "about.organisation_note"}}
        </p>
      </div>
      <div>
        <label for={{this.purposeId}}>{{t "about.purpose"}}</label>
        <textarea
          aria-describedby={{this.purposeNoteId}}
          id={{this.purposeId}}
          maxlength="2000"
          required={{this.siteSettings.discourse_apim_ask_purpose}}
          rows="3"
          value={{this.purpose}}
          {{on "input" this.typePurpose}}
        ></textarea>
        <p class="apim-note" id={{this.purposeNoteId}}>
          {{t "about.purpose_note"}}
        </p>
      </div>
      <div class="apim-actions">
        <DButton
          class="btn-primary"
          @isLoading={{this.saving}}
          @label={{@buttonLabel}}
          @type="submit"
        />
        <DButton class="btn-flat" @action={{@onCancel}} @label="cancel" />
      </div>
    </form>
  </template>
}
