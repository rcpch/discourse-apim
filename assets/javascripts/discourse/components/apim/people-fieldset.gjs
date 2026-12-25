import Component from "@glimmer/component";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import { formatNumber, ignoreEnter, t } from "../../lib/apim.js";

// Takes what FormKit gives @onRegisterApi
export function chosenPeople(formApi) {
  return (formApi?.get("people") ?? []).filter(({ chosen }) => chosen);
}

// Once each, however many of the keys are theirs. "addressOf" says how to reach whoever has a
// key, if there's a way, and "describe" how they've used all of theirs.
export function peopleWith(keys, addressOf, describe) {
  const people = new Map();

  for (const key of keys) {
    const address = addressOf(key);

    if (address) {
      people.set(address, [...(people.get(address) ?? []), key]);
    }
  }

  return [...people].map(([address, theirs]) => ({
    name: address,
    about: [
      ...placesOf(address, theirs),
      theirs.length > 1
        ? t("people.keys", { number: formatNumber(theirs.length) })
        : theirs[0].name,
      describe(theirs),
    ]
      .filter(Boolean)
      .join(", "),
    key_ids: theirs.map(({ id }) => id),
    chosen: true,
  }));
}

// Some are only known by their address, so there's no need to say it twice
function placesOf(address, keys) {
  const places = keys.map(
    (key) =>
      key.organisation ??
      key.name_from_team ??
      (key.owner?.only_team ? null : key.customer)
  );

  return new Set(places.filter((place) => place?.toLowerCase() !== address));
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
