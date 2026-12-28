import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import {
  agreedWith,
  focusAfterRender,
  formatDate,
  joinSentences,
  mailtoLink,
  t,
} from "../../lib/apim.js";

const DATE = "YYYY-MM-DD";
const SUSPEND = "suspend";
const ASK = "ask";
const NOW = "now";

// For your team to turn a customer's key off or get it replaced, and say why
export default class ApimKeyControl extends Component {
  @service dialog;

  @tracked draft = null;
  @tracked saving = false;

  form = null;
  path = `/apim/dashboard/keys/${this.args.apiKey.id}`;
  tomorrow = moment().add(1, "day").format(DATE);

  get canReplace() {
    return this.args.canManage && this.args.apiKey.state === "active";
  }

  // Azure has other reasons for a key not to work, such as waiting for somebody to approve it
  get canReactivate() {
    return this.args.canManage && this.args.apiKey.state === "suspended";
  }

  get isAsked() {
    return this.args.apiKey.notice?.kind === "replacement_due";
  }

  // What's been done about it, or what they've been asked to do
  get about() {
    const { notice, replacing_since, state } = this.args.apiKey;

    if (!notice) {
      return state === "suspended" ? t("key_control.suspended_in_azure") : null;
    }

    const { kind, created_at, due_on } = notice;
    const date = formatDate(created_at);
    // They could have left since
    const username = notice.username ?? t("key_control.someone");

    if (this.isAsked) {
      return joinSentences(
        t("key_control.asked_by", { username, date, due: formatDate(due_on) }),
        t(`key_control.${replacing_since ? "started" : "not_started"}`)
      );
    }

    return t(`key_control.${kind}_by`, { username, date });
  }

  get customerCanSee() {
    const { owner } = this.args.apiKey;
    return (
      owner && (!owner.only_team || agreedWith(this.args.apiKey) === "ours")
    );
  }

  get whoSeesWhy() {
    const { owner } = this.args.apiKey;
    return owner
      ? t("key_control.to_owner", { owner: owner.name })
      : t("key_control.to_next_owner");
  }

  get tellThem() {
    const { owner } = this.args.apiKey;
    return this.customerCanSee
      ? null
      : t(`key_control.tell_${owner ? "customer" : "whoever"}`);
  }

  get nowAbout() {
    const { owner, replacing_since } = this.args.apiKey;
    return replacing_since
      ? t("key_control.now_started")
      : joinSentences(
          t("key_control.now_about"),
          t(`key_control.${owner ? "now_if" : "now_no_owner"}`)
        );
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  start(what) {
    const { notice, owner } = this.args.apiKey;
    const { due_on, new_spare, reason } = this.isAsked ? notice : {};

    this.draft =
      what === SUSPEND
        ? { what, reason: "" }
        : {
            what: owner ? ASK : NOW,
            due_on:
              due_on > this.tomorrow
                ? due_on
                : moment().add(4, "weeks").format(DATE),
            reason: reason ?? "",
            new_spare: new_spare ?? false,
          };
    focusAfterRender(".apim-key-control :is(input, textarea)");
  }

  @action
  stop() {
    this.draft = null;
    focusAfterRender(".apim-key-control .btn");
  }

  @action
  async send({ what, due_on, new_spare, reason }) {
    try {
      if (what === SUSPEND) {
        await this.change("suspend", "PUT", "suspended", { reason });
      } else if (what === NOW) {
        await this.change("replace", "PUT", "replaced", { reason });
      } else {
        const data = { due_on, new_spare, reason };
        await this.change("replacement-request", "POST", "asked", data);
      }
    } catch (error) {
      this.form.addError("reason", {
        title: t("key_control.reason"),
        message: extractError(error),
      });
    }
  }

  @action
  reactivate() {
    this.dialog.confirm({
      title: t("key_control.reactivate_title"),
      message: t("key_control.reactivate_about"),
      confirmButtonLabel: "discourse_apim.key_control.reactivate",
      didConfirm: () => this.changeNow("reactivate", "PUT", "reactivated"),
    });
  }

  @action
  withdraw() {
    return this.changeNow("replacement-request", "DELETE", "withdrawn");
  }

  async change(endpoint, type, done, data) {
    const apiKey = await ajax(`${this.path}/${endpoint}.json`, { type, data });
    this.draft = null;
    this.args.onChange(apiKey, t(`key_control.${done}`));
    focusAfterRender(
      ".apim-key-control [tabindex='-1'], .apim-key-control .btn"
    );
  }

  // For what doesn't need a reason
  async changeNow(...change) {
    this.saving = true;

    try {
      await this.change(...change);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    {{#if (or this.about this.canReplace)}}
      <div
        class="apim-key-control
          {{if (or this.about this.draft) 'apim-advice'}}
          {{if @apiKey.notice.overdue '--needs-attention'}}"
      >
        {{#if this.about}}
          <p tabindex="-1">{{this.about}}</p>
        {{/if}}
        {{#if @apiKey.notice}}
          <p class="apim-quote">{{@apiKey.notice.reason}}</p>
        {{/if}}

        {{#if this.draft}}
          <Form
            @data={{this.draft}}
            @onRegisterApi={{this.registerForm}}
            @onSubmit={{this.send}}
            as |form data|
          >
            {{#if (eq data.what "suspend")}}
              <p>{{t "key_control.suspend_about"}}</p>
            {{else if @apiKey.owner}}
              <form.Field
                @format="full"
                @name="what"
                @showTitle={{false}}
                @title={{t "key_control.replace_how"}}
                @type="radio-group"
                @validation="required"
                as |field|
              >
                <field.Control
                  @title={{t "key_control.replace_how"}}
                  as |group|
                >
                  <group.Radio @value="ask" as |radio|>
                    <radio.Title>{{t "key_control.ask"}}</radio.Title>
                    <radio.Description>
                      {{t "key_control.ask_about"}}
                    </radio.Description>
                  </group.Radio>
                  <group.Radio @value="now" as |radio|>
                    <radio.Title>{{t "key_control.now"}}</radio.Title>
                    <radio.Description>{{this.nowAbout}}</radio.Description>
                  </group.Radio>
                </field.Control>
              </form.Field>
            {{else}}
              <p>{{this.nowAbout}}</p>
            {{/if}}

            {{#if (eq data.what "ask")}}
              <form.Field
                @name="due_on"
                @title={{t "key_control.due_on"}}
                @type="input-date"
                @validation="required|dateAfterOrEqual:{{this.tomorrow}}"
                as |field|
              >
                <field.Control min={{this.tomorrow}} />
              </form.Field>
              {{#unless @apiKey.replacing_since}}
                <form.Field
                  @format="full"
                  @name="new_spare"
                  @title={{t "key_control.new_spare"}}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control>
                    {{t "key_control.new_spare_about"}}
                  </field.Control>
                </form.Field>
              {{/unless}}
            {{/if}}

            <form.Field
              @description={{this.whoSeesWhy}}
              @format="full"
              @name="reason"
              @title={{t "key_control.reason"}}
              @type="textarea"
              @validation="required:trim|length:1,1000"
              as |field|
            >
              <field.Control @height={{90}} />
            </form.Field>
            {{#if this.tellThem}}
              <p>
                {{this.tellThem}}
                {{#if @writeTo}}
                  <a href={{mailtoLink @writeTo}}>{{@writeTo}}</a>
                {{/if}}
              </p>
            {{/if}}

            <form.Actions>
              {{#if (eq data.what "suspend")}}
                <form.Submit
                  class="btn-danger"
                  @label="discourse_apim.key_control.suspend"
                />
              {{else if (eq data.what "now")}}
                <form.Submit
                  class="btn-danger"
                  @label="discourse_apim.key_control.replace"
                />
              {{else}}
                <form.Submit @label="discourse_apim.key_control.send" />
              {{/if}}
              <form.Button
                class="btn-flat"
                @action={{this.stop}}
                @label="cancel"
              />
            </form.Actions>
          </Form>
        {{else}}
          <div class="apim-actions">
            {{#if this.canReplace}}
              <DButton
                class="btn-default btn-small apim-key-control__suspend"
                @action={{fn this.start "suspend"}}
                @icon="circle-pause"
                @label="discourse_apim.key_control.suspend"
              />
              <DButton
                class="btn-default btn-small apim-key-control__replace"
                @action={{fn this.start "replace"}}
                @icon="rotate"
                @label="discourse_apim.key_control.replace"
              />
              {{#if this.isAsked}}
                <DButton
                  class="btn-default btn-small"
                  @action={{this.withdraw}}
                  @isLoading={{this.saving}}
                  @label="discourse_apim.key_control.withdraw"
                />
              {{/if}}
            {{else if this.canReactivate}}
              <DButton
                class="btn-default btn-small"
                @action={{this.reactivate}}
                @isLoading={{this.saving}}
                @label="discourse_apim.key_control.reactivate"
              />
            {{/if}}
          </div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
