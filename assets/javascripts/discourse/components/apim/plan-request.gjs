import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, formatDate, joinList, t } from "../../lib/apim.js";
import { describeLimits } from "./plans.gjs";

// Asks your team to move a key to a different plan, and says so until they've answered
export default class ApimPlanRequest extends Component {
  @service a11y;
  @service currentUser;

  @tracked draft = null;
  @tracked withdrawing = false;

  form = null;
  path = `/apim/keys/${this.args.apiKey.id}/plan-request.json`;

  get id() {
    return `apim-plan-request-${this.args.apiKey.id}`;
  }

  get isOwn() {
    const { plan_request } = this.args.apiKey;
    return plan_request.username === this.currentUser.username;
  }

  get waiting() {
    const { plan, username, created_at } = this.args.apiKey.plan_request;

    return t(`plan_request.${this.isOwn ? "yours" : "theirs"}`, {
      plan,
      username,
      date: formatDate(created_at),
    });
  }

  // Anyone who can answer somebody else's has a button for that instead
  get canWithdraw() {
    const { path } = this.args.apiKey.plan_request;
    return this.args.canManage && (this.isOwn || !path);
  }

  // What they'd be able to call that they can't now
  @action
  extraApis(plan) {
    const current = this.args.apiKey.apis.map(({ name }) => name);
    const extra = plan.apis.filter((name) => !current.includes(name));
    return extra.length
      ? t("plan_request.extra_apis", { names: joinList(...extra) })
      : null;
  }

  @action
  find(planId) {
    return this.args.apiKey.plans_to_request.find(({ id }) => id === planId);
  }

  @action
  registerForm(form) {
    this.form = form;
  }

  @action
  start() {
    const plans = this.args.apiKey.plans_to_request;
    this.draft = { plan_id: plans.length === 1 ? plans[0].id : "", reason: "" };
    focusAfterRender(`#${this.id} input`);
  }

  @action
  stop() {
    this.draft = null;
    focusAfterRender(`#${this.id} .btn`);
  }

  @action
  async send(data) {
    try {
      await ajax(this.path, { type: "POST", data });
      await this.args.onChange();
      this.draft = null;
      focusAfterRender(`#${this.id} p`);
    } catch (error) {
      this.form.addError("plan_id", {
        title: t("plan_request.plan"),
        message: extractError(error),
      });
    }
  }

  @action
  async withdraw() {
    this.withdrawing = true;

    try {
      await ajax(this.path, { type: "DELETE" });
      await this.args.onChange();
      this.a11y.announce(t("plan_request.withdrawn"));
      focusAfterRender(`#${this.id} .btn`);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.withdrawing = false;
    }
  }

  <template>
    {{#if @apiKey.plan_request}}
      <div class="apim-advice apim-plan-request" id={{this.id}}>
        <p tabindex="-1">{{this.waiting}}</p>
        <div class="apim-actions">
          {{#if @apiKey.plan_request.path}}
            <DButton
              class="btn-default btn-small"
              @href={{getURL @apiKey.plan_request.path}}
              @label="discourse_apim.plan_request.answer"
            />
          {{/if}}
          {{#if this.canWithdraw}}
            <DButton
              class="btn-default btn-small"
              @action={{this.withdraw}}
              @isLoading={{this.withdrawing}}
              @label="discourse_apim.plan_request.withdraw"
            />
          {{/if}}
        </div>
      </div>
    {{else if this.draft}}
      <div class="apim-advice apim-plan-request" id={{this.id}}>
        <p>{{t "plan_request.about"}}</p>
        <Form
          @data={{this.draft}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.send}}
          as |form data|
        >
          <form.Field
            @format="full"
            @name="plan_id"
            @showTitle={{false}}
            @title={{t "plan_request.plan"}}
            @type="radio-group"
            @validation="required"
            as |field|
          >
            <field.Control @title={{t "plan_request.plan"}} as |group|>
              {{#each @apiKey.plans_to_request key="id" as |plan|}}
                <group.Radio @value={{plan.id}} as |radio|>
                  <radio.Title>{{plan.name}}</radio.Title>
                  {{#each (describeLimits plan) as |limit|}}
                    <radio.Description>{{limit}}</radio.Description>
                  {{/each}}
                  {{#let (this.extraApis plan) as |apis|}}
                    {{#if apis}}
                      <radio.Description>{{apis}}</radio.Description>
                    {{/if}}
                  {{/let}}
                </group.Radio>
              {{/each}}
            </field.Control>
          </form.Field>
          {{#let (this.find data.plan_id) as |plan|}}
            {{#if plan.description}}
              <div class="apim-prose">
                <h4>{{t "plan_request.about_plan" name=plan.name}}</h4>
                {{trustHTML plan.description}}
              </div>
            {{/if}}
          {{/let}}
          <form.Field
            @description={{t "plan_request.reason_about"}}
            @format="full"
            @name="reason"
            @title={{t "plan_request.reason"}}
            @type="textarea"
            @validation="required:trim|length:1,1000"
            as |field|
          >
            <field.Control @height={{90}} />
          </form.Field>
          <form.Actions>
            <form.Submit @label="discourse_apim.plan_request.send" />
            <form.Button
              class="btn-flat"
              @action={{this.stop}}
              @label="cancel"
            />
          </form.Actions>
        </Form>
      </div>
    {{else if @apiKey.plans_to_request}}
      <div class="apim-plan-request" id={{this.id}}>
        <div class="apim-actions">
          <DButton
            class="btn-default btn-small"
            @action={{this.start}}
            @label="discourse_apim.plan_request.start"
          />
        </div>
      </div>
    {{/if}}
  </template>
}
