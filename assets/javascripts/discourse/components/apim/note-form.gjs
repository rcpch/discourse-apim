import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { t } from "../../lib/apim.js";

const HIDE_FOR = ["month", "quarter", "year"];

const hideLabel = (choice) => t(`notes.hide_${choice}`);

// For your team to say what's happened, and take a customer off the contact list for a while
export default class ApimNoteForm extends Component {
  @tracked text = "";
  @tracked hideFor = null;
  @tracked saving = false;

  get id() {
    return `apim-note-${this.args.keyId}`;
  }

  get hideId() {
    return `${this.id}-hide`;
  }

  get cannotSave() {
    return !this.text.trim() && !this.hideFor;
  }

  @action
  typeText(event) {
    this.text = event.target.value;
  }

  @action
  chooseHideFor(choice) {
    this.hideFor = choice;
  }

  @action
  async save(event) {
    event.preventDefault();
    this.saving = true;

    try {
      const { notes } = await ajax(
        `/apim/follow-ups/${this.args.keyId}/notes.json`,
        {
          type: "POST",
          data: { text: this.text, hide_for: this.hideFor },
        }
      );
      await this.args.onSave(notes);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <form class="apim-form apim-note-form" {{on "submit" this.save}}>
      <div>
        <label for={{this.id}}>{{t "notes.text"}}</label>
        <textarea
          id={{this.id}}
          maxlength="5000"
          rows="3"
          value={{this.text}}
          {{on "input" this.typeText}}
        ></textarea>
      </div>
      <div>
        <label for={{this.hideId}}>{{t "notes.hide"}}</label>
        <DNativeSelect
          id={{this.hideId}}
          @nonePlaceholder={{t "notes.hide_none"}}
          @onChange={{this.chooseHideFor}}
          @value={{this.hideFor}}
          as |select|
        >
          {{#each HIDE_FOR as |choice|}}
            <select.Option @value={{choice}}>{{hideLabel
                choice
              }}</select.Option>
          {{/each}}
        </DNativeSelect>
      </div>
      <div class="apim-actions">
        <DButton
          class="btn-primary"
          @disabled={{this.cannotSave}}
          @isLoading={{this.saving}}
          @label="discourse_apim.notes.save"
          @type="submit"
        />
        <DButton class="btn-flat" @action={{@onCancel}} @label="cancel" />
      </div>
    </form>
  </template>
}
