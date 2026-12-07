import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";

// A minimal editable list of subscription names. Discourse's own SimpleList lives
// in the admin bundle, which plugins can't import from a non-admin route.
export default class ReportingSubscriptionsList extends Component {
  @tracked values = [...(this.args.values ?? [])];
  @tracked newValue = "";

  get canAdd() {
    const value = this.newValue.trim();
    return value.length > 0 && !this.values.includes(value);
  }

  @action
  updateNewValue(event) {
    this.newValue = event.target.value;
  }

  @action
  addOnEnter(event) {
    if (event.key === "Enter") {
      event.preventDefault();
      this.add();
    }
  }

  @action
  add() {
    if (!this.canAdd) {
      return;
    }

    this.values = [...this.values, this.newValue.trim()];
    this.newValue = "";
    this.args.onChange?.(this.values);
  }

  @action
  remove(value) {
    this.values = this.values.filter((v) => v !== value);
    this.args.onChange?.(this.values);
  }

  <template>
    <div class="reporting-subscriptions-list">
      <ul class="reporting-subscriptions-values">
        {{#each this.values as |value|}}
          <li class="reporting-subscriptions-value">
            <span class="reporting-subscriptions-name">{{value}}</span>
            <button
              type="button"
              class="btn btn-default btn-small"
              {{on "click" (fn this.remove value)}}
            >Remove</button>
          </li>
        {{/each}}
      </ul>
      <div class="reporting-subscriptions-add">
        <input
          type="text"
          placeholder="Subscription name"
          value={{this.newValue}}
          {{on "input" this.updateNewValue}}
          {{on "keydown" this.addOnEnter}}
        />
        <button
          type="button"
          class="btn btn-primary btn-small"
          disabled={{if this.canAdd false true}}
          {{on "click" this.add}}
        >Add</button>
      </div>
    </div>
  </template>
}
