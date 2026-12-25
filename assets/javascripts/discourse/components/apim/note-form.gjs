import Component from "@glimmer/component";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { t } from "../../lib/apim.js";

const HIDE_FOR = ["month", "quarter", "year"];

const hideLabel = (choice) => t(`notes.hide_${choice}`);
const isEmpty = ({ text, hide_for }) => !text?.trim() && !hide_for;

// For your team to say what's happened, and take a customer off the contact list for a while
export default class ApimNoteForm extends Component {
  draft = { text: "", hide_for: null };

  @action
  async save({ text, hide_for }) {
    try {
      const { notes } = await ajax(
        `/apim/follow-ups/${this.args.keyId}/notes.json`,
        { type: "POST", data: { text, hide_for } }
      );
      await this.args.onSave(notes);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <Form
      class="apim-note-form"
      @data={{this.draft}}
      @onSubmit={{this.save}}
      as |form data|
    >
      <form.Field
        @format="full"
        @name="text"
        @showOptional={{false}}
        @title={{t "notes.text"}}
        @type="textarea"
        @validation="length:0,5000"
        as |field|
      >
        <field.Control @height={{90}} />
      </form.Field>
      <form.Field
        @format="full"
        @name="hide_for"
        @showOptional={{false}}
        @title={{t "notes.hide"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <DNativeSelect
            id={{field.id}}
            @nonePlaceholder={{t "notes.hide_none"}}
            @onChange={{field.set}}
            @value={{field.value}}
            as |select|
          >
            {{#each HIDE_FOR as |choice|}}
              <select.Option @value={{choice}}>{{hideLabel
                  choice
                }}</select.Option>
            {{/each}}
          </DNativeSelect>
        </field.Control>
      </form.Field>
      <form.Actions>
        <form.Submit
          @disabled={{isEmpty data}}
          @label="discourse_apim.notes.save"
        />
        <form.Button class="btn-flat" @action={{@onCancel}} @label="cancel" />
      </form.Actions>
    </Form>
  </template>
}
