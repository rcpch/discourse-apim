import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import {
  focusAfterRender,
  formatDate,
  joinSentences,
  t,
} from "../../lib/apim.js";
import ApimIdleCheckFields, { newIdleCheck } from "./idle-check-fields.gjs";

// For your team to ask if a key that nobody's using is still needed, and see what they've heard
export default class ApimIdleControl extends Component {
  @tracked draft = null;
  @tracked saving = null;

  form = null;

  get isOverdue() {
    return this.args.apiKey.idle_check?.state === "overdue";
  }

  get isWaiting() {
    return this.isOverdue || this.args.apiKey.idle_check?.state === "waiting";
  }

  get canAsk() {
    return Boolean(this.args.apiKey.unused?.contact);
  }

  get about() {
    const { idle_check, unused } = this.args.apiKey;

    if (this.isWaiting) {
      const { created_at, due_on, state } = idle_check;
      // They could have left since
      const username = idle_check.username ?? t("key_control.someone");

      return joinSentences(
        t("idle_check.asked_by", { username, date: formatDate(created_at) }),
        t(`idle_check.${state}`, { date: formatDate(due_on) })
      );
    }

    if (idle_check?.state === "kept") {
      return t("idle_check.kept_on", {
        date: formatDate(idle_check.resolved_at, { year: "numeric" }),
      });
    }

    return unused && !unused.contact
      ? t("idle_check.add_contact", {
          date: formatDate(unused.since, { year: "numeric" }),
        })
      : null;
  }

  get to() {
    const { contact } = this.args.apiKey.unused;
    return t("idle_check.to_one", { contact });
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  start() {
    this.draft = newIdleCheck();
    focusAfterRender(".apim-idle-control input");
  }

  @action
  stop() {
    this.draft = null;
    focusAfterRender(".apim-idle-control .btn");
  }

  @action
  async ask(data) {
    try {
      const { keys } = await ajax("/apim/dashboard/idle-checks.json", {
        type: "POST",
        data: { ...data, key_ids: this.args.apiKey.id },
      });
      this.draft = null;
      this.finish(keys[0], "asked");
    } catch (error) {
      this.form.addError("due_on", {
        title: t("key_control.due_on"),
        message: extractError(error),
      });
    }
  }

  @action
  keep() {
    return this.answer("keep", "kept");
  }

  // If the date's gone, it's because nobody answered, rather than because they said so
  @action
  retire() {
    return this.answer("retire", "turned_off", { unanswered: this.isOverdue });
  }

  async answer(endpoint, done, data) {
    this.saving = endpoint;

    try {
      const { id } = this.args.apiKey;
      const path = `/apim/dashboard/keys/${id}/${endpoint}.json`;
      this.finish(await ajax(path, { type: "PUT", data }), done);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = null;
    }
  }

  // Once it's been turned off, the next part of the window says so
  finish(apiKey, done) {
    this.args.onChange(apiKey, t(`idle_check.${done}`));
    focusAfterRender(
      ":is(.apim-idle-control, .apim-key-control) [tabindex='-1']"
    );
  }

  <template>
    {{#if (or this.about this.canAsk)}}
      <div
        class="apim-idle-control
          {{if (or this.isWaiting this.draft) 'apim-advice'}}
          {{if this.isOverdue '--needs-attention'}}"
      >
        {{#if this.about}}
          <p tabindex="-1">{{this.about}}</p>
        {{/if}}

        {{#if this.draft}}
          <Form
            @data={{this.draft}}
            @onRegisterApi={{this.registerForm}}
            @onSubmit={{this.ask}}
            as |form|
          >
            <ApimIdleCheckFields @form={{form}} @to={{this.to}} />
            <form.Actions>
              <form.Submit @label="discourse_apim.idle_check.send" />
              <form.Button
                class="btn-flat"
                @action={{this.stop}}
                @label="cancel"
              />
            </form.Actions>
          </Form>
        {{else if this.canAsk}}
          <div class="apim-actions">
            <DButton
              class="btn-default btn-small"
              @action={{this.start}}
              @icon="circle-question"
              @label="discourse_apim.idle_check.ask"
            />
          </div>
        {{else if (and this.isWaiting @canManage)}}
          <div class="apim-actions">
            <DButton
              class="btn-default btn-small"
              @action={{this.keep}}
              @isLoading={{eq this.saving "keep"}}
              @label="discourse_apim.idle_check.needed"
            />
            <DButton
              class="btn-default btn-small"
              @action={{this.retire}}
              @isLoading={{eq this.saving "retire"}}
              @label={{if
                this.isOverdue
                "discourse_apim.idle_check.turn_off"
                "discourse_apim.idle_check.not_needed"
              }}
            />
          </div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
