import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import {
  focusAfterRender,
  formatDate,
  formatNumber,
  t,
} from "../../lib/apim.js";
import ApimIdleCheckFields, {
  newIdleCheck,
} from "../apim/idle-check-fields.gjs";
import ApimPeopleFieldset, {
  chosenPeople,
  peopleWith,
} from "../apim/people-fieldset.gjs";

const latest = (keys) =>
  keys
    .map(({ unused }) => unused.since)
    .sort()
    .at(-1);

// Asks lots of customers at once if they still need keys that nobody's using
export default class ApimAskIfNeeded extends Component {
  @service toasts;

  @tracked flash = null;
  @tracked form = null;
  @tracked sending = false;

  draft = {
    ...newIdleCheck(),
    people: peopleWith(
      this.args.model.keys,
      ({ unused }) => unused?.contact,
      (keys) =>
        t("idle_check.unused_since", {
          date: formatDate(latest(keys), { year: "numeric" }),
        })
    ),
  };

  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender(".apim-filters .btn-primary", { onlyIfLost: true });
  }

  get chosen() {
    return chosenPeople(this.form);
  }

  get sendLabel() {
    const count = this.chosen.length;
    return t("contact_customers.send", { count, number: formatNumber(count) });
  }

  // Nobody's address is known for some, and it's too soon to ask about others
  get leftOut() {
    const { keys } = this.args.model;

    return [
      ["no_contact", ({ unused }) => unused && !unused.contact],
      ["left_out", ({ unused }) => !unused],
    ]
      .map(([why, matches]) => [why, keys.filter(matches).length])
      .filter(([, count]) => count)
      .map(([why, count]) =>
        t(`idle_check.${why}`, { count, number: formatNumber(count) })
      );
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async send({ due_on, message }) {
    const { closeModal, model } = this.args;
    const people = this.chosen;
    this.sending = true;
    this.flash = null;

    try {
      const { keys } = await ajax("/apim/dashboard/idle-checks.json", {
        type: "POST",
        data: {
          key_ids: people.flatMap(({ key_ids }) => key_ids).join(","),
          due_on,
          message,
        },
      });
      const asked = new Set(keys.map(({ id }) => id));
      const count = people.filter(({ key_ids }) =>
        key_ids.some((id) => asked.has(id))
      ).length;

      model.onUpdate(keys);
      closeModal();
      this.toasts.success({
        duration: "long",
        data: {
          message: t("contact_customers.sent", {
            count,
            number: formatNumber(count),
          }),
        },
      });
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.sending = false;
    }
  }

  <template>
    <DModal
      class="apim-ask-if-needed-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @submitOnEnter={{false}}
      @title={{t "idle_check.ask"}}
    >
      <:body>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.send}}
          as |form|
        >
          <ApimIdleCheckFields @form={{form}} @to={{t "idle_check.to_each"}} />
          <ApimPeopleFieldset
            @form={{form}}
            @formApi={{this.form}}
            @title={{t "idle_check.who"}}
          >
            {{#each this.leftOut as |note|}}
              <p class="apim-note">{{note}}</p>
            {{/each}}
          </ApimPeopleFieldset>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.form.submit}}
          @disabled={{not this.chosen.length}}
          @isLoading={{this.sending}}
          @translatedLabel={{this.sendLabel}}
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
