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
  agreedWith,
  focusAfterRender,
  formatNumber,
  t,
} from "../../lib/apim.js";
import ApimPeopleFieldset, {
  chosenPeople,
  peopleWith,
} from "../apim/people-fieldset.gjs";

const DATE = "YYYY-MM-DD";

// They'd have to join before they could replace it themselves
const hasNoAccount = (key) =>
  key.state === "active" &&
  agreedWith(key) !== "ours" &&
  (!key.owner || key.owner.only_team);

// Their new key is the spare, which somebody could have seen too
const hasStarted = (key) =>
  key.state === "active" && key.replacing_since && !hasNoAccount(key);

// Asks lots of customers at once to replace their keys by a date
export default class ApimAskToReplace extends Component {
  @service toasts;

  @tracked flash = null;
  @tracked form = null;
  @tracked sending = false;

  tomorrow = moment().add(1, "day").format(DATE);
  draft = {
    due_on: moment().add(4, "weeks").format(DATE),
    reason: "",
    new_spare: false,
    people: peopleWith(
      this.args.model.keys,
      ({ can_ask_to_replace, owner }) =>
        can_ask_to_replace ? `@${owner.name}` : null,
      (keys) => this.#describe(keys)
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

  get leftOut() {
    const others = this.args.model.keys.filter(
      ({ can_ask_to_replace }) => !can_ask_to_replace
    );
    const noAccount = others.filter(hasNoAccount).length;
    const started = others.filter(hasStarted).length;

    return [
      ["no_account", noAccount],
      ["started", started],
      ["left_out", others.length - noAccount - started],
    ]
      .filter(([, count]) => count)
      .map(([why, count]) =>
        t(`bulk_replace.${why}`, { count, number: formatNumber(count) })
      );
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  async send({ due_on, reason, new_spare }) {
    const { closeModal, model } = this.args;
    const people = this.chosen;
    this.sending = true;
    this.flash = null;

    try {
      const { keys } = await ajax("/apim/dashboard/replacement-requests.json", {
        type: "POST",
        data: {
          key_ids: people.flatMap(({ key_ids }) => key_ids).join(","),
          due_on,
          reason,
          new_spare,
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

  #describe(keys) {
    if (!this.args.model.usageKnown) {
      return null;
    }

    const count = keys.reduce((sum, { calls }) => sum + calls, 0);
    return t("bulk_invite.calls", { count, number: formatNumber(count) });
  }

  <template>
    <DModal
      class="apim-ask-to-replace-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @submitOnEnter={{false}}
      @title={{t "bulk_replace.ask_title"}}
    >
      <:body>
        <p>{{t "bulk_replace.ask_about"}}</p>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.send}}
          as |form|
        >
          <form.Field
            @name="due_on"
            @title={{t "key_control.due_on"}}
            @type="input-date"
            @validation="required|dateAfterOrEqual:{{this.tomorrow}}"
            as |field|
          >
            <field.Control min={{this.tomorrow}} />
          </form.Field>
          <form.Field
            @description={{t "bulk_replace.reason_about"}}
            @format="full"
            @name="reason"
            @title={{t "key_control.reason"}}
            @type="textarea"
            @validation="required:trim|length:1,1000"
            as |field|
          >
            <field.Control @height={{90}} />
          </form.Field>
          <form.Field
            @format="full"
            @name="new_spare"
            @title={{t "key_control.new_spare"}}
            @type="checkbox"
            as |field|
          >
            <field.Control>{{t "key_control.new_spare_about"}}</field.Control>
          </form.Field>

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
