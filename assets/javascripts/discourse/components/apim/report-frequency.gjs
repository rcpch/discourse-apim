import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { t } from "../../lib/apim.js";

const choiceLabel = (choice) => t(`reports.${choice}`);

// How often someone gets an email. @onChoose saves it, and returns whether it worked.
export default class ApimReportFrequency extends Component {
  @tracked choice = null;

  // What they've just chosen, until it's saved
  get frequency() {
    return this.choice ?? this.args.frequency;
  }

  // The arrow keys pass through each choice, so they can be on to the next before the last
  // one is saved
  @action
  async choose(frequency) {
    const saving = this.choice !== null;
    this.choice = frequency;

    if (saving) {
      return;
    }

    let saved;

    do {
      frequency = this.choice;
      saved = await this.args.onChoose(frequency);
    } while (saved && this.choice !== frequency);

    this.choice = null;
  }

  <template>
    <fieldset>
      <legend>{{@question}}</legend>
      {{#each @choices as |choice|}}
        <label class="checkbox-label">
          <input
            checked={{eq choice this.frequency}}
            name="apim-report-frequency"
            type="radio"
            value={{choice}}
            {{on "change" (fn this.choose choice)}}
          />
          {{choiceLabel choice}}
        </label>
      {{/each}}
    </fieldset>
  </template>
}
