# Shared badge and button used by every section. Text arguments are escaped by
# the tag helpers; callers pass copy from content/rally.json.
module ComponentsHelper
  BADGE_TONES = {
    "playable" => "green", "open" => "green", "success" => "green",
    "breezy" => "amber", "duplicate" => "amber",
    "not_today" => "grey", "closed" => "grey"
  }.freeze

  BUTTON_VARIANTS = %w[ball ghost court].freeze

  # rally_badge("not_today", copy("live.verdicts.notToday"))
  def rally_badge(variant, text, **html)
    tone = BADGE_TONES.fetch(variant.to_s) do
      raise ArgumentError, "unknown badge variant: #{variant.inspect}"
    end

    classes = [ "badge", "badge--#{tone}", "badge--#{variant.to_s.tr('_', '-')}", html.delete(:class) ]
    tag.span(text, class: classes, **html)
  end

  # A link when href is given, otherwise a native <button>. Always contains a
  # hidden spinner and a label span; the spinner shows only under aria-busy.
  def rally_button(text, variant:, href: nil, type: "button", loading: false, **html)
    variant = variant.to_s
    raise ArgumentError, "unknown button variant: #{variant.inspect}" unless BUTTON_VARIANTS.include?(variant)

    attributes = html.dup
    classes = [ "btn", "btn--#{variant}", attributes.delete(:class) ]
    content = safe_join([
      tag.span(class: "btn__spinner", "aria-hidden": "true"),
      tag.span(text, class: "btn__label")
    ])

    if loading
      attributes[:aria] = (attributes[:aria] || {}).merge(busy: "true")
    end

    if href
      if loading
        attributes[:aria] = attributes[:aria].merge(disabled: "true")
        attributes[:tabindex] = "-1"
      end
      tag.a(content, href: href, class: classes, **attributes)
    else
      attributes[:disabled] = true if loading
      tag.button(content, type: type, class: classes, **attributes)
    end
  end
end
