require "json"

module Rally
  # Every visible string on the page lives in content/rally.json. Views read it
  # through ContentHelper#copy / #copy_fill, which delegate here.
  module Content
    PATH = Rails.root.join("content", "rally.json")

    PLACEHOLDER = /\{([A-Za-z0-9_]+)\}/

    class << self
      # Returns the frozen value at a dotted path, e.g. get("live.heading").
      # Raises KeyError naming the full path when any segment is missing.
      def get(key)
        path = key.to_s
        path.split(".").reduce(data) do |node, segment|
          unless node.is_a?(Hash) && node.key?(segment)
            raise KeyError, "content key not found: #{path}"
          end
          node[segment]
        end
      end

      # Replaces each {name} with values[name].to_s in one pass. String or symbol
      # keys are accepted; a placeholder with no matching key is left untouched.
      def fill(template, values = {})
        template.to_s.gsub(PLACEHOLDER) do |match|
          name = Regexp.last_match(1)
          if values.key?(name)
            values[name].to_s
          elsif values.key?(name.to_sym)
            values[name.to_sym].to_s
          else
            match
          end
        end
      end

      private
        def data
          @data ||= deep_freeze(JSON.parse(File.read(PATH)))
        end

        def deep_freeze(value)
          case value
          when Hash then value.each_value { |v| deep_freeze(v) }
          when Array then value.each { |v| deep_freeze(v) }
          end
          value.freeze
        end
    end
  end
end
