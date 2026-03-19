require "eagerbeaver/version"

# Validates that ActiveRecord association preload chains (includes, preload,
# eager_load) reference associations that actually exist on their models.
# Catches broken association names at test time before they fail in production.
class EagerBeaver
  def initialize(model, preloads)
    @model = model
    @preloads = preloads
  end

  # Returns a flat list of error strings, one per invalid association found.
  # trace() returns a nested array with nils for valid associations, so
  # flatten.compact strips that down to just the errors.
  def errors
    trace(model, preloads).flatten.compact
  end

  private

  # Recursively walks the preload structure and validates each association.
  # Rails accepts preloads in three forms that mirror the recursion here:
  #   Array  — multiple associations on the same model: [:posts, :comments]
  #   Hash   — nested associations: { posts: :comments }
  #   Symbol — a single association name: :posts
  # Returns nil for valid associations, an error string for invalid ones.
  def trace(model, assoc)
    model_string = model.to_s.singularize.classify

    if assoc.is_a?(Array)
      assoc.map { |a| trace(model, a) }
    elsif assoc.is_a?(Hash)
      # Validate the nested (child) associations against the target model,
      # then also validate the parent association itself against the current model.
      val = Array(trace(association_name(model_string, assoc.keys.first), assoc.values.first))
      val << trace(model, assoc.keys.first)
    elsif assoc.is_a?(Symbol) && !model_string.constantize.reflect_on_all_associations.map(&:name).include?(assoc)
      "#{assoc} is not an association of #{model_string}"
    end
  end

  # Resolves an association name (which may be an alias) to the actual target
  # model name. Handles two kinds of aliases:
  #   - `has_many :x, through: :y, source: :z` (through-associations)
  #   - `has_one :x, class_name: "Y"` (explicit class name)
  # Returns the model name string that the association points to.
  def association_name(model_string, association_name_or_alias)
    association = match_association(model_string.to_s, association_name_or_alias)
    return association_name_or_alias unless association

    options = association.options

    if options[:through] && options[:source]
      # For through-associations, resolve the intermediate model first, then
      # resolve the source association on that intermediate model.
      source = options[:source_type] || options[:source]
      through = association_name(model_string, options[:through]) ||
        association_name(options[:through], source)
      association_name(through, source)
    else
      options[:class_name] || association_name_or_alias
    end
  end

  # Finds the reflection object for a given association name on a model.
  def match_association(model_string, association)
    constantize(model_string).reflect_on_all_associations.find { |a| a.name == association }
  end

  # Converts a string to a model constant. Handles both CamelCase ("Post")
  # and snake_case ("blog_post") naming since association names can come in
  # either form depending on how they're defined.
  def constantize(model_string)
    if model_string.first == model_string.first.upcase
      model_string.singularize.constantize
    else
      model_string.split('_').map(&:capitalize).join.singularize.constantize
    end
  end

  attr_reader :model, :preloads
end
