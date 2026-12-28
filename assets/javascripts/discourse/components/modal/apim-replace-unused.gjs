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

// Replaces lots of keys at once that nobody's used for a year, in case they aren't safe
export default class ApimReplaceUnused extends Component {
  @service toasts;

  @tracked flash = null;
  @tracked form = null;
  @tracked sending = false;

  keys = this.args.model.keys.filter(({ unused }) => unused?.for_a_year);
  draft = {
    reason: "",
    people: this.keys.map(({ customer, id, name, unused }) => ({
      name: customer,
      about: joinList(
        name,
        t("idle_check.unused_since", {
          date: formatDate(unused.since, { year: "numeric" }),
        })
      ),
      key_ids: [id],
      chosen: true,
    })),
  };

  willDestroy() {
    super.willDestroy(...arguments);
    focusAfterRender(".apim-filters .btn-primary", { onlyIfLost: true });
  }

  get chosenIds() {
    return chosenPeople(this.form).flatMap(({ key_ids }) => key_ids);
  }

  get submitLabel() {
    return this.#count("replace_chosen", this.chosenIds.length);
  }

  get cannotTell() {
    const chosen = new Set(this.chosenIds);
    const count = this.keys.filter(
      ({ id, owner }) => chosen.has(id) && (!owner || owner.only_team)
    ).length;
    return count ? this.#count("cannot_tell", count) : null;
  }

  get tooRecent() {
    const count = this.args.model.keys.length - this.keys.length;
    return count ? this.#count("too_recent", count) : null;
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  // Azure's told about each of them in turn, so we hear when it's finished
  @action
  async replace({ reason }) {
    this.sending = true;
    this.flash = null;

    try {
      const { keys } = await ajax("/apim/dashboard/replacements.json", {
        type: "POST",
        data: { key_ids: this.chosenIds.join(","), reason },
      });

      this.args.closeModal();
      this.toasts.success({
        duration: "long",
        data: { message: this.#count("replacing", keys) },
      });
    } catch (error) {
      this.flash = extractError(error);
    } finally {
      this.sending = false;
    }
  }

  #count(name, count) {
    return t(`bulk_replace.${name}`, { count, number: formatNumber(count) });
  }

  <template>
    <DModal
      class="apim-replace-unused-modal"
      @closeModal={{@closeModal}}
      @flash={{this.flash}}
      @flashType="error"
      @submitOnEnter={{false}}
      @title={{t "bulk_replace.unused_title"}}
    >
      <:body>
        <p>{{t "bulk_replace.unused_about"}}</p>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.replace}}
          as |form|
        >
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
          <ApimPeopleFieldset
            @form={{form}}
            @formApi={{this.form}}
            @title={{t "bulk_replace.which"}}
          >
            {{#if this.cannotTell}}
              <p>{{this.cannotTell}}</p>
            {{/if}}
            {{#if this.tooRecent}}
              <p class="apim-note">{{this.tooRecent}}</p>
            {{/if}}
          </ApimPeopleFieldset>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-danger"
          @action={{this.form.submit}}
          @disabled={{not this.chosenIds.length}}
          @isLoading={{this.sending}}
          @translatedLabel={{this.submitLabel}}
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
