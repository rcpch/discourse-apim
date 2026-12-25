# frozen_string_literal: true

require_dependency "reviewable"

# Somebody asking for their API key to be moved to a different plan. There's only ever one of
# these for each key, so asking again reopens the last one.
class ReviewableApimPlanRequest < Reviewable
  # The plans' names are from when they asked, as the key might have been moved since
  store_accessor :payload, :plan_id, :plan, :current_plan, :reason

  def self.approval_style?
    true
  end

  def self.polymorphic_class_for(name)
    name == DiscourseApim::Key.polymorphic_name ? DiscourseApim::Key : super
  end

  # Discourse shows these to every moderator or none of them, so they all need to be managers
  def self.for_moderators?
    moderators = Group::AUTO_GROUPS.values_at(:moderators, :staff)

    [
      SiteSetting.discourse_apim_dashboard_groups_map,
      SiteSetting.discourse_apim_manager_groups_map,
    ].all? { |groups| groups.intersect?(moderators) }
  end

  # There's nothing to move once a key has been deleted in Azure
  def self.close_for_deleted_keys
    pending
      .where.not(target_id: DiscourseApim::Key.select(:id))
      .find_each do |request|
        request.explain("errors.key_deleted", Discourse.system_user)
        request.transition_to(:ignored, Discourse.system_user)
      end
  end

  # What to tell the customer when turning them down
  def self.additional_args(params)
    { reason: params[:reason] }
  end

  def visible_to?(guardian)
    guardian.is_admin? || (reviewable_by_moderator && guardian.is_moderator?)
  end

  def build_actions(actions, guardian, args)
    return if !pending?
    # From the customer's own page, rather than the review queue
    return actions.add(:withdraw) if args[:by_customer]
    return if !guardian.can_manage_apim?

    build_action(actions, :approve_apim_plan, icon: "check")
    build_action(actions, :decline_apim_plan, icon: "xmark")
  end

  def perform_approve_apim_plan(performed_by, args)
    result = create_failure
    guardian = args[:guardian] || performed_by.guardian

    DiscourseApim::Key::MoveToPlan.call(guardian:, params: { key_id: target_id, plan_id: }) do
      on_success { result = create_result(:success, :approved) }
      on_model_not_found(:key) { result.errors.add(:base, problem("key_deleted")) }
      on_failed_policy(:key_is_working) { result.errors.add(:base, problem("key_not_working")) }
      on_model_not_found(:plan) { result.errors.add(:base, problem("plan_deleted")) }
      on_failed_policy(:can_still_call_everything) do
        result.errors.add(:base, problem("plan_covers_less", plan:))
      end
      on_exceptions(DiscourseApim::AzureApim::Error) do |error|
        result.errors.add(:base, problem("not_moved", error: error.message))
      end
      on_failure { raise Discourse::InvalidAccess }
    end

    send_answer("apim_plan_approved") if result.success?
    result
  end

  # The reason stays with the request as a note, so it's still there if they ask again
  def perform_decline_apim_plan(performed_by, args)
    reason = args[:reason].to_s.strip
    return create_failure(problem("reason_missing")) if reason.empty?

    note = reviewable_notes.new(user: performed_by, content: reason)
    return create_failure(note.errors.full_messages.first) if !note.save

    send_answer("apim_plan_declined", reason:)
    create_result(:success, :rejected)
  end

  def perform_withdraw(performed_by, args)
    explain("plan_request.withdrawn", performed_by)
    create_result(:success, :ignored)
  end

  # For whoever reviews these, as Discourse only says that nobody answered it
  def explain(name, user)
    content = I18n.t("discourse_apim.#{name}", locale: SiteSetting.default_locale)
    reviewable_notes.create!(user:, content:)
  end

  private

  def build_action(actions, id, icon:)
    label = "discourse_apim.plan_request.#{id}.title"
    bundle = actions.add_bundle("#{self.id}-#{id}", icon:, label:)

    actions.add(id, bundle:) do |action|
      action.icon = icon
      action.label = label
      action.completed_message = "discourse_apim.plan_request.#{id}.completed"
    end
  end

  def create_failure(message = nil)
    create_result(:failure) do |result|
      result.errors = ActiveModel::Errors.new(self)
      result.errors.add(:base, message) if message
    end
  end

  def problem(name, **facts)
    I18n.t("discourse_apim.errors.#{name}", **facts)
  end

  # A message rather than a notification, so that they get an email if they're not here, and so
  # that they can reply to your team
  def send_answer(type, **details)
    team = DiscourseApim.team
    questions = "discourse_apim.questions.#{team ? "reply" : "contact"}"

    Jobs.enqueue(
      :send_system_message,
      user_id: created_by_id,
      message_type: type,
      message_options: {
        from_system: true,
        target_group_names: team&.name,
        plan:,
        current_plan:,
        url: Discourse.base_url + DiscourseApim.owner_path(target&.owner || created_by),
        questions: I18n.t(questions, locale: created_by.effective_locale),
        **details,
      },
    )
  end
end

# == Schema Information
#
# Table name: reviewables
#
#  id                      :bigint           not null, primary key
#  force_review            :boolean          default(FALSE), not null
#  latest_score            :datetime
#  payload                 :json
#  potential_spam          :boolean          default(FALSE), not null
#  potentially_illegal     :boolean          default(FALSE)
#  reject_reason           :text
#  reviewable_by_moderator :boolean          default(FALSE), not null
#  score                   :float            default(0.0), not null
#  status                  :integer          default("pending"), not null
#  target_type             :string
#  type                    :string           not null
#  type_source             :string           default("unknown"), not null
#  version                 :integer          default(0), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  category_id             :integer
#  created_by_id           :integer          not null
#  target_created_by_id    :integer
#  target_id               :integer
#  topic_id                :integer
#
# Indexes
#
#  idx_reviewables_score_desc_created_at_desc                  (score DESC,created_at DESC)
#  index_reviewables_on_reviewable_by_group_id                 (reviewable_by_group_id)
#  index_reviewables_on_status_and_created_at                  (status,created_at)
#  index_reviewables_on_status_and_score                       (status,score)
#  index_reviewables_on_status_and_type                        (status,type)
#  index_reviewables_on_target_created_by_id                   (target_created_by_id)
#  index_reviewables_on_target_id_where_post_type_eq_post      (target_id) WHERE ((target_type)::text = 'Post'::text)
#  index_reviewables_on_topic_id_and_status_and_created_by_id  (topic_id,status,created_by_id)
#  index_reviewables_on_type_and_target_id                     (type,target_id) UNIQUE
#
