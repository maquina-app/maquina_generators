class Assistant::Tools::ReadGuideSection < Assistant::Tool
  description "Reads one section of the app's guide in full, by the id search_guide returned."
  parameter :id, description: "The section's id"

  def execute(id:)
    section = Assistant::Guide.find(id)
    return {error: "No guide section has that id."} unless section

    {id: cite(section.id), title: section.title, text: section.text}
  end
end
