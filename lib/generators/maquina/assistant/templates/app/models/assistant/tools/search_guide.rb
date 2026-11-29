class Assistant::Tools::SearchGuide < Assistant::Tool
  description "Searches the app's guide. Returns the id, title and an excerpt of the sections that mention the words."
  parameter :query, description: "The words to look for"

  def execute(query:)
    sections = Assistant::Guide.search(query)
    return {results: [], note: "Nothing in the guide matches."} if sections.empty?

    {results: sections.map { |section| {id: cite(section.id), title: section.title, excerpt: section.text.truncate(300)} }}
  end
end
