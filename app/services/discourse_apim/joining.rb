# frozen_string_literal: true

module DiscourseApim
  # Puts translated pieces together in whatever way suits the language. Leaves out blank ones.
  module Joining
    def self.sentences(*parts)
      join("sentences", parts)
    end

    def self.list(*parts)
      join("list", parts)
    end

    def self.labelled(label, text)
      join("labelled", [label, text])
    end

    def self.bracketed(text, more)
      join("bracketed", [text, more])
    end

    def self.join(kind, parts)
      parts.compact_blank.reduce do |first, second|
        I18n.t("discourse_apim.joining.#{kind}", first:, second:)
      end
    end
    private_class_method :join
  end
end
