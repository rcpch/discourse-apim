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
  joinList,
  t,
} from "../../lib/apim.js";
import ApimPeopleFieldset, { chosenPeople } from "../apim/people-fieldset.gjs";

// Turns off lots of keys at once, where nobody's said in time that they're still needed
export default class ApimRetireKeys extends Component {
  @service toasts;

  @tracked flash = null;
  @tracked form = null;
  @tracked sending = false;

  draft = {
    people: this.args.model.keys.map(({ customer, id, idle_check, name }) => ({
      name: customer,
      about: joinList(
        name,
        t("idle_check.asked_on", { date: formatDate(idle_check.created_at) })
      ),
      key_ids: [id],
      chosen: true,
    })),
  };

  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender(".apim-filters .btn-primary", { onlyIfLost: true });
  }

  get chosen() {
    return chosenPeople(this.form);
  }

  get submitLabel() {
    return this.#count("retire_chosen", this.chosen.length);
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  // Azure's told about each of them in turn, so we hear when it's finished
  @action
  async retire() {
    this.sending = true;
    this.flash = null;

    try {
      const { keys } = await ajax("/apim/dashboard/idle-checks/retire.json", {
        type: "POST",
        data: { key_ids: this.chosen.flatMap(({ key_ids }) => key_ids).join() },
      });

      this.args.closeModal();
      this.toasts.success({
        duration: "long",
        data: { message: this.#count("retiring", keys) },
      });
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.sending = false;
    }
  }

  #count(name, count) {
    return t(`idle_check.${name}`, { count, number: formatNumber(count) });
  }

  <template>
    <DModal
      class="apim-retire-keys-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @submitOnEnter={{false}}
      @title={{t "idle_check.retire_title"}}
    >
      <:body>
        <p>{{t "idle_check.retire_about"}}</p>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.retire}}
          as |form|
        >
          <ApimPeopleFieldset
            @form={{form}}
            @formApi={{this.form}}
            @title={{t "idle_check.which"}}
          />
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-danger"
          @action={{this.form.submit}}
          @disabled={{not this.chosen.length}}
          @isLoading={{this.sending}}
          @translatedLabel={{this.submitLabel}}
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
