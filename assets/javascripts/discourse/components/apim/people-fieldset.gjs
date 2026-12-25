import Component from "@glimmer/component";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import { ignoreEnter } from "../../lib/apim.js";

// Takes what FormKit gives @onRegisterApi
export function chosenPeople(formApi) {
  return (formApi?.get("people") ?? []).filter(({ chosen }) => chosen);
}

// Everyone who's about to be written to, so that some can be left out. They're the form's
// "people", and each has a name, something about them and whether they're chosen.
export default class ApimPeopleFieldset extends Component {
  get people() {
    return this.args.formApi?.get("people") ?? [];
  }

  get allChosen() {
    return this.people.every(({ chosen }) => chosen);
  }

  @action
  toggleAll() {
    const chosen = !this.allChosen;
    this.args.formApi.set(
      "people",
      this.people.map((person) => ({ ...person, chosen }))
    );
  }

  <template>
    <@form.Fieldset class="apim-people" @title={{@title}}>
      {{yield}}
      <DButton
        class="btn-default btn-small"
        @action={{this.toggleAll}}
        @label={{if
          this.allChosen
          "discourse_apim.people.choose_none"
          "discourse_apim.people.choose_all"
        }}
      />
      <@form.Collection @name="people" as |collection index person|>
        <collection.Field
          @name="chosen"
          @title={{person.name}}
          @type="checkbox"
          as |field|
        >
          <field.Control {{on "keydown" ignoreEnter}}>
            {{person.about}}
          </field.Control>
        </collection.Field>
      </@form.Collection>
    </@form.Fieldset>
  </template>
}
